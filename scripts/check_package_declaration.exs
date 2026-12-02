# Use Hex's source and requirement selection without creating a release archive.
Mix.start()

root = Path.expand("..", __DIR__)

Mix.Project.in_project(:charter_agreement_signer, root, fn _project ->
  hex_build = Mix.Task.get!("hex.build")
  Hex.start()

  build = hex_build.prepare_package()
  %{meta: meta, organization: organization} = build
  %{name: name, app: app} = meta
  app = to_string(app)

  declaration = ".github/hex-packages.json" |> File.read!() |> JSON.decode!()

  with %{^name => entry} when map_size(declaration) == 1 <- declaration,
       %{"app" => ^app, "directory" => ".", "files" => expected, "requirements" => requirements}
       when is_list(expected) <- entry do
    actual =
      Enum.reject(meta.files, fn path ->
        case File.lstat!(path).type do
          :directory -> true
          :regular -> false
          type -> Mix.raise("Non-regular Hex package input #{path}: #{type}")
        end
      end)

    unless Enum.sort(actual) == Enum.sort(expected) do
      Mix.raise(
        "Hex file declaration drift. Missing: #{inspect(expected -- actual)}. " <>
          "Unexpected: #{inspect(actual -- expected)}."
      )
    end

    actual_requirements =
      Map.new(meta.requirements, fn requirement ->
        {requirement.name,
         %{
           "app" => to_string(requirement.app),
           "optional" => requirement.optional,
           "requirement" => requirement.requirement,
           "repository" => requirement.repository
         }}
      end)

    unless actual_requirements == requirements do
      Mix.raise("Hex requirements differ from .github/hex-packages.json")
    end

    hex_build.print_info(build, organization)
  else
    _ -> Mix.raise("Hex declaration must describe the root Mix package")
  end
end)
