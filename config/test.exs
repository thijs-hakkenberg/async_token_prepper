import Config

# BDD: Gherkin .feature files live under features/ and are compiled into ExUnit
# tests by Cabbage. Step-definition modules live alongside them as *_test.exs.
config :cabbage, features: "features/"

# In test, start with no repos configured; individual tests inject config via
# AsyncTokenPrepper.Config.Store.put/1 or start their own throwaway repos.
config :async_token_prepper, repos: []

config :logger, level: :warning
