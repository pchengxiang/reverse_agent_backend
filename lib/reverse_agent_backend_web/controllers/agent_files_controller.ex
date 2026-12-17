defmodule ReverseAgentBackendWeb.AgentFilesController do
  use ReverseAgentBackendWeb, :controller
  alias ReverseAgentBackend.AgentFiles

  def session(conn, _) do
    id =
      get_session(conn, :agent_workspace_id) ||
        Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

    conn
    |> put_session(:agent_workspace_id, id)
    |> json(%{csrf: Plug.CSRFProtection.get_csrf_token()})
  end

  def open(conn, params), do: execute(conn, :open, params)
  def close(conn, _), do: execute(conn, :close, %{})
  def desk(conn, params), do: execute(conn, :desk, params)

  def tool(conn, %{"operation" => operation} = params) do
    case %{"list" => :list, "list_desk" => :list_desk, "read" => :read, "write" => :write}[
           operation
         ] do
      nil -> conn |> put_status(400) |> json(%{ok: false, error: "不支援的工具。"})
      op -> execute(conn, op, params)
    end
  end

  def tool(conn, _), do: conn |> put_status(400) |> json(%{ok: false, error: "無效的請求。"})

  defp execute(conn, operation, params) do
    case get_session(conn, :agent_workspace_id) do
      nil ->
        conn |> put_status(401) |> json(%{ok: false, error: "尚未建立工作階段。"})

      id ->
        case AgentFiles.request(id, operation, params) do
          {:ok, result} -> json(conn, Map.put(result, :ok, true))
          {:error, reason} -> conn |> put_status(403) |> json(%{ok: false, error: reason})
        end
    end
  end
end
