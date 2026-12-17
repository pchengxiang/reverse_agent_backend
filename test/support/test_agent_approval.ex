defmodule ReverseAgentBackend.TestAgentApproval do
  def confirm(_), do: Application.get_env(:reverse_agent_backend, :test_agent_approval, true)
end
