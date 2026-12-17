defmodule ReverseAgentBackend.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      ReverseAgentBackendWeb.Telemetry,
      {DNSCluster,
       query: Application.get_env(:reverse_agent_backend, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: ReverseAgentBackend.PubSub},
      ReverseAgentBackend.AgentFiles,
      # Start a worker by calling: ReverseAgentBackend.Worker.start_link(arg)
      # {ReverseAgentBackend.Worker, arg},
      # Start to serve requests, typically the last entry
      ReverseAgentBackendWeb.Endpoint,
      ReverseAgentBackend.LSP.LspServer
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: ReverseAgentBackend.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    ReverseAgentBackendWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
