# Releasing the Hex packages

`ash_manticore` and `ash_shortuuid` are published to Hex from this repository.

## A new version

1. Set `@version` in the package's `mix.exs`, and add the version to its `CHANGELOG.md`.
2. Once that is on `main`, push a tag named after the package and version, such as
   `ash_shortuuid-v0.1.1`. The "Release Hex package" workflow runs the tests and publishes.
3. Approve the release on hex.pm within seven days.

## The first version

Hex doesn't let a workflow create a package, so 0.1.0 is published by hand, from the package's
folder:

```sh
mix hex.user auth
mix hex.publish
```

Then push its `v0.1.0` tag, which the workflow ignores and the docs link to, and add a workload
identity under the package's settings on hex.pm:

- Repository: `flirtual/flirtual`
- Workflow: `hex-release.yaml`
- Environment: `hex`
