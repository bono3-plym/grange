defmodule Grange.Brewing do
  @moduledoc """
  Brewery batches: load one crop stack, then brew one finished item every 30
  seconds until the stack is empty.

  The brewery accepts standard crops for drinks and rare mutant crops for
  potions. Input is taken from the barn so the server remains the authority on
  produce; every finished item goes back to the barn and the farm is broadcast.
  Every finished item also has a small chance to yield a bonus Luck Potion.
  """

  import Ecto.Query

  alias Grange.{Barn, Brewery, Crops, Repo}

  @max_stack 99
  @luck_bonus_chance 0.02

  @recipes %{
    "wheat" => {"beer", "Beer"},
    "tomato" => {"tomato_juice", "Tomato Juice"},
    "lettuce" => {"lettuce_juice", "Lettuce Juice"},
    "midas_wheat" => {"growth_potion", "Growth Potion"},
    "frost_lettuce" => {"capital_gain_potion", "Capital Gain Potion"},
    "sunburst_tomato" => {"speed_potion", "Speed Potion"}
  }

  @doc "How long one finished item takes; e2e shortens this through `:brew_ms`."
  @spec brew_ms() :: pos_integer()
  def brew_ms, do: Application.get_env(:grange, :brew_ms, 30_000)

  @doc "Most crops one stack may hold."
  @spec max_stack() :: pos_integer()
  def max_stack, do: @max_stack

  @doc "Chance that each finished item also yields a Luck Potion."
  @spec luck_bonus_chance() :: float()
  def luck_bonus_chance, do: @luck_bonus_chance

  @doc "Whether one finished item rolls the bonus Luck Potion."
  @spec luck_bonus?((-> float())) :: boolean()
  def luck_bonus?(rng \\ fn -> :rand.uniform() end), do: rng.() < @luck_bonus_chance

  @doc "Allowed input crop id -> `{output item, display name}`."
  @spec recipes() :: map()
  def recipes, do: @recipes

  @doc "The owner's brewery state, or nil when they have not built one."
  @spec status(String.t()) :: map() | nil
  def status(owner) do
    case Repo.get_by(Brewery, owner: owner, property: "brewery") do
      nil -> nil
      row -> view(row)
    end
  end

  @doc "Runs an insert/remove/start action for the owner."
  @spec action(String.t(), map()) :: {:ok, map()} | {:error, String.t()}
  def action(owner, action) when is_map(action) do
    case Repo.transaction(fn -> run(owner, action) end) do
      {:ok, result} -> {:ok, result}
      {:error, reason} when is_binary(reason) -> {:error, reason}
      {:error, _reason} -> {:error, "could not update brewery"}
    end
  end

  def action(_owner, _action), do: {:error, "invalid brewery action"}

  @doc "Finishes every batch whose timer elapsed; returns the owners that changed."
  @spec finish_due(integer()) :: [String.t()]
  def finish_due(now) do
    from(b in Brewery,
      where: b.status == "brewing" and not is_nil(b.ready_at) and b.ready_at <= ^now
    )
    |> Repo.all()
    |> Enum.flat_map(&finish(&1, now))
    |> Enum.uniq()
  end

  defp finish(row, now) do
    case Repo.transaction(fn -> finish_row(row, now) end) do
      {:ok, _result} -> [row.owner]
      {:error, _reason} -> []
    end
  end

  defp finish_row(row, now) do
    started_at = row.started_at || now
    elapsed = max(0, now - started_at)

    completed =
      if row.input_count > 0,
        do: min(row.input_count, max(1, div(elapsed, brew_ms()))),
        else: 0

    output = row.output_item

    if output && completed > 0 do
      Barn.add(row.owner, output, completed)
      lucky = Enum.count(1..completed, fn _ -> luck_bonus?() end)
      if lucky > 0, do: Barn.add(row.owner, "luck_potion", lucky)
    end

    remaining = max(0, row.input_count - completed)

    if output && remaining > 0 do
      next_start = started_at + completed * brew_ms()

      row
      |> Ecto.Changeset.change(
        input_count: remaining,
        started_at: next_start,
        ready_at: next_start + brew_ms(),
        last_output: output,
        last_output_at: now
      )
      |> Repo.update!()
    else
      clear_batch(row, output, now)
    end
  end

  defp clear_batch(row, output, now) do
    row
    |> Ecto.Changeset.change(
      status: "idle",
      input_item: nil,
      input_count: 0,
      output_item: nil,
      started_at: nil,
      ready_at: nil,
      last_output: output,
      last_output_at: now
    )
    |> Repo.update!()
  end

  defp run(owner, action) do
    case fetch(action, "kind") do
      "insert" ->
        insert(owner, fetch(action, "item"), fetch(action, "count"))

      "remove" ->
        remove(owner)

      "start" ->
        start(owner)

      _ ->
        Repo.rollback("invalid brewery action")
    end
  end

  defp insert(owner, item, raw_count) do
    row = row!(owner)
    {output, _name} = recipe!(item)
    count = normalize_count(raw_count)

    cond do
      row.status != "idle" ->
        Repo.rollback("the brewery is busy")

      row.input_item && row.input_item != item ->
        Repo.rollback("take back the #{input_name(row.input_item)} first")

      row.input_count + count > @max_stack ->
        Repo.rollback("the brewery is full")

      Map.get(Barn.map(owner), item, 0) < count ->
        Repo.rollback("you need #{count} #{String.downcase(input_name(item))} in your barn")

      true ->
        :ok = Barn.sell(owner, item, count)

        row
        |> Ecto.Changeset.change(
          input_item: item,
          input_count: row.input_count + count,
          output_item: output
        )
        |> Repo.update!()

        result(owner)
    end
  end

  defp remove(owner) do
    row = row!(owner)

    cond do
      row.status != "idle" ->
        Repo.rollback("the brewery is busy")

      is_nil(row.input_item) ->
        Repo.rollback("the brewery is empty")

      true ->
        Barn.add(owner, row.input_item, row.input_count)

        row
        |> Ecto.Changeset.change(input_item: nil, input_count: 0, output_item: nil)
        |> Repo.update!()

        result(owner)
    end
  end

  defp start(owner) do
    row = row!(owner)

    cond do
      row.status != "idle" ->
        Repo.rollback("the brewery is already brewing")

      is_nil(row.input_item) or row.input_count <= 0 ->
        Repo.rollback("add a crop first")

      true ->
        now = System.system_time(:millisecond)

        row
        |> Ecto.Changeset.change(
          status: "brewing",
          started_at: now,
          ready_at: now + brew_ms()
        )
        |> Repo.update!()

        result(owner)
    end
  end

  defp row!(owner) do
    case Repo.get_by(Brewery, owner: owner, property: "brewery") do
      nil -> Repo.rollback("build a brewery first")
      row -> row
    end
  end

  defp recipe!(item) do
    case Map.fetch(@recipes, item) do
      {:ok, recipe} -> recipe
      :error -> Repo.rollback("the brewery does not accept that crop")
    end
  end

  defp normalize_count(nil), do: 1
  defp normalize_count(count) when is_integer(count) and count > 0, do: min(count, @max_stack)
  defp normalize_count(_count), do: 1

  defp input_name(item) do
    case Crops.get(item) do
      %{name: name} -> name
      _ -> item
    end
  end

  defp result(owner), do: %{brewery: status(owner), barn: Barn.map(owner)}

  defp view(row) do
    %{
      status: row.status,
      input_item: row.input_item,
      input_count: row.input_count,
      output_item: row.output_item,
      started_at: row.started_at,
      ready_at: row.ready_at,
      last_output: row.last_output,
      last_output_at: row.last_output_at
    }
  end

  defp fetch(map, key), do: Map.get(map, key) || Map.get(map, String.to_atom(key))
end
