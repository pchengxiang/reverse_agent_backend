import Config

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :reverse_agent_backend, ReverseAgentBackendWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "pcKkWTbdfTDpTMSKxvoxmUheqB6UYEdKOR8FN5gmsTslgsO0FzBe7ldc7EbVRJih",
  server: false

# In test we don't send emails
config :reverse_agent_backend, ReverseAgentBackend.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true
