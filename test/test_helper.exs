# Define the Mox mock for the LLM provider behaviour up front so any test
# (unit or BDD feature) can set expectations against it.
Mox.defmock(AsyncTokenPrepper.LLM.ProviderMock, for: AsyncTokenPrepper.LLM.Provider)

ExUnit.start()
