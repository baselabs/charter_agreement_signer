defmodule CharterLifecycle.LockParityTest do
  @moduledoc "Protocol lock parity between the example and library."
  use ExUnit.Case, async: true

  test "the example and library use the same tested protocol source" do
    dependency =
      Enum.find(Mix.Project.config()[:deps], &(elem(&1, 0) == :charter_agreement_protocol))

    if tuple_size(dependency) == 3 and Keyword.has_key?(elem(dependency, 2), :path) do
      version = to_string(Application.spec(:charter_agreement_protocol, :vsn))
      assert elem(dependency, 1) == "== #{version}"
    else
      assert elem(dependency, 1) == "~> 2.0"

      example_lock = File.read!("mix.lock")
      library_lock = File.read!(Path.expand("../../mix.lock", File.cwd!()))
      assert "2." <> _ = protocol_version(library_lock)
      assert protocol_version(example_lock) == protocol_version(library_lock)
    end
  end

  defp protocol_version(lock_source) do
    case Regex.run(
           ~r/"charter_agreement_protocol":\s*\{:hex,\s*:charter_agreement_protocol,\s*"([^"]+)"/,
           lock_source
         ) do
      [_, version] -> version
      nil -> nil
    end
  end
end
