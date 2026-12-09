defmodule Grange.BrewingTest do
  @moduledoc false
  use ExUnit.Case, async: false

  alias Grange.{Accounts, Barn, Brewery, Brewing, FarmStore, Repo}

  setup do
    FarmStore.reset()
    Accounts.reset()
    :ok
  end

  defp build(owner \\ "Alice") do
    FarmStore.ensure(owner)
    Repo.insert!(%Brewery{owner: owner, property: "brewery"})
  end

  defp action(owner, kind, extra \\ %{}) do
    Brewing.action(owner, Map.merge(%{"kind" => kind}, extra))
  end

  test "one wheat becomes one beer after the 30-second cycle" do
    build()
    Barn.add("Alice", "wheat", 1)

    assert {:ok, inserted} = action("Alice", "insert", %{"item" => "wheat"})
    assert inserted.brewery.input_item == "wheat"
    assert inserted.brewery.input_count == 1
    assert inserted.brewery.output_item == "beer"
    assert Barn.map("Alice")["wheat"] == 0

    assert {:ok, started} = action("Alice", "start")
    assert started.brewery.status == "brewing"
    assert started.brewery.ready_at == started.brewery.started_at + Brewing.brew_ms()

    assert FarmStore.tick(started.brewery.ready_at) == ["Alice"]
    assert Barn.map("Alice")["beer"] == 1

    finished = Brewing.status("Alice")
    assert finished.status == "idle"
    assert finished.input_item == nil
    assert finished.last_output == "beer"
  end

  test "a loaded stack brews one item per cycle" do
    build()
    Barn.add("Alice", "wheat", 3)
    assert {:ok, inserted} = action("Alice", "insert", %{"item" => "wheat", "count" => 3})
    assert inserted.brewery.input_count == 3

    assert {:ok, started} = action("Alice", "start")
    finish = started.brewery.started_at + 3 * Brewing.brew_ms()

    assert FarmStore.tick(finish) == ["Alice"]
    assert Barn.map("Alice")["beer"] == 3

    finished = Brewing.status("Alice")
    assert finished.status == "idle"
    assert finished.input_count == 0
    assert finished.last_output == "beer"
  end

  test "each accepted crop has the right drink or potion recipe" do
    recipes = [
      {"wheat", "beer"},
      {"tomato", "tomato_juice"},
      {"lettuce", "lettuce_juice"},
      {"midas_wheat", "growth_potion"},
      {"frost_lettuce", "capital_gain_potion"},
      {"sunburst_tomato", "speed_potion"}
    ]

    for {crop, output} <- recipes do
      owner = "Chef" <> Macro.camelize(crop)
      build(owner)
      Barn.add(owner, crop, 1)
      assert {:ok, inserted} = action(owner, "insert", %{"item" => crop})
      assert inserted.brewery.output_item == output
    end
  end

  test "a stack can only hold one crop type and requires the barn stock" do
    build()
    Barn.add("Alice", "wheat", 1)
    Barn.add("Alice", "tomato", 1)

    assert {:ok, _} = action("Alice", "insert", %{"item" => "wheat"})

    assert {:error, message} = action("Alice", "insert", %{"item" => "tomato"})
    assert message =~ "take back"

    assert {:error, message} = action("Alice", "insert", %{"item" => "wheat", "count" => 2})
    assert message == "you need 2 wheat in your barn"
  end

  test "a batch can only be brewing once" do
    build()
    Barn.add("Alice", "wheat", 1)
    assert {:ok, _} = action("Alice", "insert", %{"item" => "wheat"})
    assert {:ok, _} = action("Alice", "start")

    assert {:error, "the brewery is busy"} =
             action("Alice", "insert", %{"item" => "wheat"})

    assert {:error, "the brewery is already brewing"} = action("Alice", "start")
  end

  test "removing crops returns the whole stack to the barn" do
    build()
    Barn.add("Alice", "wheat", 3)
    assert {:ok, _} = action("Alice", "insert", %{"item" => "wheat", "count" => 3})

    assert {:ok, removed} = action("Alice", "remove")
    assert removed.brewery.input_item == nil
    assert Barn.map("Alice")["wheat"] == 3
  end

  test "the 2% luck bonus is a deterministic roll" do
    assert Brewing.luck_bonus_chance() == 0.02
    assert Brewing.luck_bonus?(fn -> 0.01 end)
    refute Brewing.luck_bonus?(fn -> 0.5 end)
  end

  test "no brewery means no brewing" do
    FarmStore.ensure("Bob")
    assert {:error, "build a brewery first"} = action("Bob", "insert", %{"item" => "wheat"})
  end
end
