# Runs against a real Manticore at MANTICORE_HOST:MANTICORE_PORT (localhost:9306), e.g.
#   docker run --rm -p 9306:9306 manticoresearch/manticore:28.4.4
{:ok, _} = AshManticore.Test.Repo.start_link()
ExUnit.start()
