# Feature tests share the same setup as unit tests. `mix test` treats each entry
# in `test_paths` as needing a helper; this defers to the canonical one so Mox
# mocks and ExUnit are only configured once.
Code.require_file("../test/test_helper.exs", __DIR__)
