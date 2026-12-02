<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Sign telemetry

Use this page to observe signing outcomes in your Elixir application. It
lists the events and their closed metadata, and shows how to attach a
handler. The application attaches any handler it needs.

## Events

| Event | Measurements | Metadata |
|---|---|---|
| `[:charter_agreement_signer, :sign, :start]` | `%{count: 1}` | `%{object: object}` |
| `[:charter_agreement_signer, :sign, :stop]` | `%{duration: native_monotonic_delta}` | `%{object: object, result_class: result_class}` |

`duration` measures the signing span in native monotonic time units.
Each event covers the whole call. Measurements omit per-callback timings.

## The closed axes

Each signing call emits one of these object atoms:

| Object | Entry point |
|---|---|
| `:descriptor` | `sign_descriptor/3` |
| `:receipt` | `sign_receipt/4` |
| `:acceptance` | `sign_acceptance/4` and `sign_party_replacement/4` |
| `:termination` | `sign_termination/4` |

The result-class axis covers these closed span outcomes:

| Class | Span result | Operator reading |
|---|---|---|
| `:ok` | `{:ok, %{...}}` | nothing |
| `:invalid_input` | `{:error, {:invalid_input, code}}` | claims, context, options, limits or profile rejected before signing; the code never rides along |
| `:invalid_key_handle` | `{:error, :invalid_key_handle}` | caller wiring: malformed handle, faulting identity callback or invalid snapshot key |
| `:signing_failed` | `{:error, :signing_failed}` | custody misconfiguration or a wrong-key race; the highest-priority signal this surface offers |
| `:verification_failed` | `{:error, :verification_failed}` | CAP finish rejected what preparation approved after the custody guard passed |
| `:refused` | `{:error, {:refused, code}}` | claims contradict the supplied view (`signing_refused`), the snapshot key does not match (`signing_key_mismatch`), or the key falls outside its descriptor scope (`signer_outside_scope`) |
| `:unsupported_substrate` | `{:error, :algorithm_unsupported_on_substrate}` | the runtime cannot verify the required algorithm |

See [Errors](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/errors.md) for the full signing return
contract. These events come from the Elixir signer.

## Attaching

```elixir
defmodule MyApp.SignerTelemetry do
  require Logger

  def handle_event(event, measurements, metadata, _config) do
    # Only these closed event/metadata axes and numeric measurements are logged.
    Logger.info(fn ->
      "charter_signer #{inspect(event)} #{inspect(measurements)} #{inspect(metadata)}"
    end)
  end
end

:telemetry.attach_many(
  "my-app-charter-signer",
  [
    [:charter_agreement_signer, :sign, :start],
    [:charter_agreement_signer, :sign, :stop]
  ],
  &MyApp.SignerTelemetry.handle_event/4,
  nil
)
```

## The value-free invariant

Metadata contains the closed atoms listed above. The emitters return
`{:error, :telemetry_invalid}` for unsupported objects or classes. Never
add key IDs, thumbprints, claims, signing bytes, or error values to the span.

## Handler failures

Telemetry detaches a handler that raises, exits, or throws. It reports the
failure on `[:telemetry, :handler, :failure]`. Attach an alert to this event
to detect when a signing handler stops reporting. Keep failure reports inside
the application's observability boundary.
