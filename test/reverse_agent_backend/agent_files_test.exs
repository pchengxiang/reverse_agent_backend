defmodule ReverseAgentBackend.AgentFilesTest do
  use ExUnit.Case, async: false
  alias ReverseAgentBackend.AgentFiles

  @tag :tmp_dir
  test "桌外唯讀、授權修改、撤銷與路徑限制", %{tmp_dir: tmp} do
    previous = Application.get_env(:reverse_agent_backend, :agent_approval)

    Application.put_env(
      :reverse_agent_backend,
      :agent_approval,
      ReverseAgentBackend.TestAgentApproval
    )

    session = make_ref()
    root = Path.join(tmp, "project")
    File.mkdir_p!(root)
    File.write!(Path.join(root, "desk.ex"), "original")
    File.write!(Path.join(root, "read.ex"), "readonly")
    File.write!(Path.join(tmp, "outside.ex"), "outside")

    on_exit(fn ->
      AgentFiles.request(session, :close)
      Application.delete_env(:reverse_agent_backend, :test_agent_approval)

      if previous,
        do: Application.put_env(:reverse_agent_backend, :agent_approval, previous),
        else: Application.delete_env(:reverse_agent_backend, :agent_approval)
    end)

    assert {:ok, _} = AgentFiles.request(session, :open, %{"root" => root})
    Application.put_env(:reverse_agent_backend, :test_agent_approval, false)

    assert {:error, _} =
             AgentFiles.request(session, :desk, %{"path" => "read.ex", "grant" => true})

    assert {:error, _} =
             AgentFiles.request(session, :write, %{"path" => "read.ex", "content" => "bad"})

    Application.put_env(:reverse_agent_backend, :test_agent_approval, true)

    assert {:ok, %{content: "readonly", onDesk: false}} =
             AgentFiles.request(session, :read, %{"path" => "read.ex"})

    assert {:error, _} =
             AgentFiles.request(session, :write, %{"path" => "read.ex", "content" => "bad"})

    assert File.read!(Path.join(root, "read.ex")) == "readonly"
    assert {:ok, _} = AgentFiles.request(session, :desk, %{"path" => "desk.ex", "grant" => true})

    assert {:ok, _} =
             AgentFiles.request(session, :write, %{"path" => "desk.ex", "content" => "updated"})

    assert File.read!(Path.join(root, "desk.ex")) == "updated"
    assert {:ok, _} = AgentFiles.request(session, :desk, %{"path" => "desk.ex", "grant" => false})

    assert {:error, _} =
             AgentFiles.request(session, :write, %{"path" => "desk.ex", "content" => "bad"})

    assert File.read!(Path.join(root, "desk.ex")) == "updated"

    for path <- ["../outside.ex", Path.join(tmp, "outside.ex"), "new.ex", "desk.ex:stream"] do
      assert {:error, _} =
               AgentFiles.request(session, :write, %{"path" => path, "content" => "bad"})
    end

    assert {:error, _} = AgentFiles.request(session, :read, %{"path" => "../outside.ex"})
    assert File.read!(Path.join(tmp, "outside.ex")) == "outside"

    case File.ln_s(Path.join(tmp, "outside.ex"), Path.join(root, "link.ex")) do
      :ok ->
        assert {:error, _} = AgentFiles.request(session, :read, %{"path" => "link.ex"})

        assert {:error, _} =
                 AgentFiles.request(session, :desk, %{"path" => "link.ex", "grant" => true})

      {:error, _} ->
        :ok
    end

    refute File.exists?(Path.join(root, "new.ex"))
    assert {:ok, %{files: files}} = AgentFiles.request(session, :list)
    assert Enum.sort(files) == ["desk.ex", "read.ex"]
  end
end
