import Config

# The settings the Ash installer writes, as the API has them without its AshPostgres types, so tests run as it does.
config :ash,
  allow_forbidden_field_for_relationships_by_default: true,
  include_embedded_source_by_default?: false,
  show_keysets_for_all_actions?: false,
  default_page_type: :keyset,
  policies: [no_filter_static_forbidden_reads?: false],
  keep_read_action_loads_when_loading?: false,
  default_actions_require_atomic?: true,
  read_action_after_action_hooks_in_order?: true,
  bulk_actions_default_to_errors?: true,
  transaction_rollback_on_error?: true,
  redact_sensitive_values_in_errors?: true,
  default_string_length_count: :codepoints,
  infer_generic_action_reactors?: false,
  many_to_many_destroy_destination_on_match?: true

if config_env() == :test do
  config :ash_rest, ash_domains: [AshRest.Test.Blog, AshRest.Test.Clash, AshRest.Test.Shelf]
  config :logger, level: :warning
end
