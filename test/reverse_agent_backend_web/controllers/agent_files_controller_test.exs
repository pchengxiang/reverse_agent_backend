defmodule ReverseAgentBackendWeb.AgentFilesControllerTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  @endpoint ReverseAgentBackendWeb.Endpoint

  test "管理端需要 CSRF，工具端不能授權工作桌" do
    conn = Plug.Test.conn(:get, "http://localhost/api/agent/session") |> get("/api/agent/session")
    %{"csrf" => csrf} = json_response(conn, 200)
    conn = conn |> recycle() |> put_private(:plug_skip_csrf_protection, false)

    assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
      conn
      |> put_req_header("origin", "http://localhost")
      |> post("/api/agent/desk", %{path: "x", grant: true})
    end

    response =
      conn
      |> put_req_header("origin", "http://localhost")
      |> put_req_header("x-csrf-token", csrf)
      |> post("/api/agent/tool", %{operation: "desk", path: "x", grant: true})

    assert %{"ok" => false} = json_response(response, 400)
  end
end
