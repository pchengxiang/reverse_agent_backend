defmodule ReverseAgentBackendWeb.Router do
  use ReverseAgentBackendWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :agent_access do
    plug ReverseAgentBackendWeb.LocalAgentAccess
    plug :fetch_session
    plug :protect_from_forgery
  end

  scope "/api/agent", ReverseAgentBackendWeb do
    pipe_through :agent_access
    get "/session", AgentFilesController, :session, log: false
    post "/open", AgentFilesController, :open, log: false
    post "/close", AgentFilesController, :close, log: false
    post "/desk", AgentFilesController, :desk, log: false
    post "/tool", AgentFilesController, :tool, log: false
  end

  scope "/", ReverseAgentBackendWeb do
    get "/", FrontendController, :index
  end

  scope "/api", ReverseAgentBackendWeb do
    pipe_through :api

    get("/health", HealthController, :index)
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:reverse_agent_backend, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through [:fetch_session, :protect_from_forgery]

      live_dashboard "/dashboard", metrics: ReverseAgentBackendWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
