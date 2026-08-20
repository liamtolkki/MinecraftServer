# GOD

GOD is a stateless, atomic OpenAI Responses API processor for the Minecraft
server. The current phase accepts one player message, makes one API request,
validates one structured decision, logs the interaction, and exits. It does
not execute Minecraft commands yet.

## Requirements

- PowerShell 7+
- `OPENAI_API_KEY` in the environment of the process invoking GOD
- An OpenAI API project with access to the configured model

Never put an API key in this directory or commit one to Git.

## Usage

```powershell
.\Invoke-God.ps1 -Player "LiamTolkkinen" -Message "God, are you listening?"
```

Optional context must be a JSON object:

```powershell
.\Invoke-God.ps1 `
    -Player "LiamTolkkinen" `
    -Message "God, are you listening?" `
    -ContextJson '{"dimension":"minecraft:overworld","onlinePlayers":1}'
```

The script writes the validated decision as JSON to standard output. Each
invocation appends one audit record to `logs\interactions.jsonl`. Logs are
excluded from Git.

## Atomicity

A named mutex permits only one invocation to call the API at a time. The
entire model response is parsed and validated before it is returned. Every
interaction has a UUID suitable for later deduplication when Minecraft action
execution is added.

## Configuration

Committed defaults live in `config.json`. To override them locally, copy it to
`config.local.json`; the local file is excluded from Git. The API key is read
only from `OPENAI_API_KEY`.

`doctrine.md` is deliberately incomplete until the GOD roleplay behavior is
defined.

