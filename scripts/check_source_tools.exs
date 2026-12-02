# The caller loads only the tool dependencies. A missing task must fail
# before Mix can try to compile the project while looking for it.
for {task, args} <- [{"credo", ["--strict"]}, {"deps.audit", []}] do
  Mix.Task.get!(task)
  Mix.Task.run(task, args)
end
