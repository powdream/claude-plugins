---
name: remote-login
description: Use when a gcloud or AWS SSO login is needed and the user cannot use the browser of this machine - they are on a phone or another computer over remote control. Covers `gcloud auth login`, `gcloud auth application-default login` (ADC), and `aws sso login --sso-session`. Triggers on "gcloud 로그인 해줘", "aws sso login 폰에서", "리모트로 로그인", "log me in from my phone", or an expired-credential error while the user is remote.
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/scripts/remote-login.sh" *)
---

# remote-login

Run the CLI login on this machine and let the user sign in on another device.
The script keeps the CLI process running in the background between turns.

```bash
SCRIPT="${CLAUDE_PLUGIN_ROOT}/scripts/remote-login.sh"
```

## gcloud

The user gets a verification code and sends it back.

1. `"$SCRIPT" start gcloud` — add `gcloud auth login` arguments after it if
   needed (an account, `--update-adc`).
2. Send the user the **whole** `https://accounts.google.com/...` URL as a
   Markdown link. Do not shorten or re-wrap it. Tell them which Google account
   to pick, and to send back the code the page shows.
3. `"$SCRIPT" code <code>` — prints the result and exits with gcloud's status.

## gcloud Application Default Credentials

For `gcloud auth application-default login` (client libraries, Terraform), use
the same three steps with `start gcloud-adc`. It is a separate credential from
`gcloud auth login`; when the user needs both, `start gcloud --update-adc` does
it with one code. If both providers are waiting, pass the provider after the
code: `"$SCRIPT" code <code> gcloud-adc`.

## AWS SSO

The device-code flow finishes by itself once the user approves.

1. Find the session name: `grep '^\[sso-session' ~/.aws/config`. Ask only when
   there are several and the context does not tell which.
2. `"$SCRIPT" start aws <sso-session>`
3. Send the user the URL that autofills the code (`...?user_code=...`), and the
   code itself, so they can compare it with what the page shows.
4. After the user says they approved, `"$SCRIPT" status aws` —
   `finished: exit=0` means logged in.

Without `--use-device-code`, AWS CLI redirects to `localhost` on this machine,
which a phone cannot reach. The script always passes it.

## Rules

- Start a login only when the user asked for it, so they never approve a code
  they did not expect.
- Before any logout or credential revoke (`aws sso logout`, `gcloud auth
  revoke`), ask whether the user can sign in right now from the device they are
  on (password manager, MFA). A logout cannot be undone, and other sessions on
  this machine lose access until the next login.
- The gcloud verification code passes through the conversation. It works once,
  and only with the process that printed the URL. Do not repeat it back or
  store it.
- A login that the user abandons stays waiting: `"$SCRIPT" cancel <gcloud|gcloud-adc|aws>`.
- Report the outcome from the command's exit status, not from the user saying
  they approved.
