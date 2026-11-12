# Brown Button: DDS and Supabase APIs

Run Oracle AI Database Free 23.26.3.0 and ORDS 26.3.1 with Oracle Backend with
Supabase APIs and Deep Data Security (DDS). The container images are pinned to
specific digests in `compose.yml`.

Copy `.env.example` to `.env` and add your IAM values. Compose supplies fixed
local demo password defaults. Then run `podman compose up -d`. Startup installs
the backend, enables DDS, and prepares the `TESTUSER` demo schema.

## Prerequisites

- Podman with a running machine and Compose support.
- Enough memory and disk space for Oracle Database, ORDS, and the Podman VM.
  The Compose file does not set a memory limit on either service.
- Ports `1521`, `8080`, and `27017` available, and no other containers named
  `fusbase-db-relational` or `fusabase-ords-relational`. Stopped containers also
  reserve their names.
- Registry access to download the Oracle images and outbound HTTPS connectivity
  from the containers to your IAM domain.
- Two active applications in one OCI IAM identity domain: a database resource
  application and an ORDS confidential client authorized for its database scope.
  The domain's signing keys must be publicly accessible. This package uses those
  applications; it does not create them.

## Enter your IAM values

For a fresh installation, copy the template and open `.env` in a text editor:

```bash
cp .env.example .env
```

Paste these values between the single quotes. The four empty fields are required.

| Field | Value to paste |
| --- | --- |
| `IAM_DOMAIN_URL` | Full identity domain URL, including `https://` and the port if needed. |
| `IAM_ORDS_CLIENT_ID` | OAuth Client ID of the ORDS confidential application. |
| `IAM_ORDS_CLIENT_SECRET` | OAuth client secret of that ORDS application. |
| `IAM_DATABASE_APP_ID` | Application ID of the database resource application, which is distinct from its OAuth Client ID. |
| `IAM_DATABASE_SCOPE` | Fully qualified database scope authorized for the ORDS client. This field is prefilled with `OracleDBDB_ACCESS_SCOPE`; change it if your registration uses a different scope. |

Keep the single quotes so characters such as `$` and `#` are treated literally.
If a value contains a single quote, escape it as `\'`. Keep the file private and
exclude it from commits. Compose reports a missing input if a required field is
empty.

## Start the stack

From this repository directory, start the services:

```bash
podman compose up -d
```

First startup takes several minutes. To follow the ORDS setup logs, run:

```bash
podman compose logs -f fusabase_ords
```

After setup finishes, press **Ctrl+C** to stop following the logs. The containers
keep running. Check their status:

```bash
podman compose ps -a
```

Both services must report `healthy`. Startup verifies DDS identity mapping and
schema enablement before ORDS becomes healthy.

## Sign in

Open the [ORDS landing page](http://localhost:8080/ords/_/landing) and choose
**Oracle Backend with Supabase APIs**. Use these demo credentials:

| Sign-in field | Value |
| --- | --- |
| Schema/path | `testuser` |
| Username | `TESTUSER` |
| Password | `testpwd` |

Create projects and applications through the backend console after signing in.

## Local demo passwords

The Compose file supplies these fixed defaults. Setup does not generate passwords.

| Account or purpose | Password |
| --- | --- |
| Database administrator (`ORACLE_PWD`) | `Welcome12345` |
| ORDS runtime | `Welcome12345` |
| TDE and TLS wallets | `Welcome12345` |
| `FUSABASE_DBA` | `baas` |
| `TESTUSER` | `testpwd` |

This package is for a local demo and uses published passwords and schema-owner
privileges. A production deployment needs managed credentials and certificates.

## Files and folders

| Path | Purpose |
| --- | --- |
| `.env` | Your IAM inputs. Compose reads this file when you start the stack. |
| `.env.example` | Blank IAM template for restoring an empty `.env`. |
| `compose.yml` | Images, services, fixed password defaults, ports, volumes, and health checks. |
| `oracle/` | Database startup and readiness SQL, including TDE setup. |
| `ords_entrypoint.d/` | Backend installation, TCPS pool configuration, automatic DDS enablement, and demo schema setup. |
| `scripts/common.sh` | Redacts credential values from bootstrap output. Used during startup. |
| `scripts/configure-listener.py` | Configures the database TCPS listener during startup. Runs inside the database container. |
| `scripts/db-health.sh` | Database health check used by Compose. |
| `scripts/ords-health.sh` | ORDS health check used by Compose. |

Services publish ports only on `127.0.0.1`: `1521` for database administration,
`8080` for ORDS HTTP, and `27017` for the MongoDB API. The ORDS database pool uses
TCPS on internal port `2484` with server certificate validation. The local TLS
certificates expire after 365 days.

## Stop and resume

To remove the containers while retaining their named volumes, run:

```bash
podman compose down
```

To resume with the same `.env` and volumes, run:

```bash
podman compose up -d
```

When moving an installation to another directory, keep the same Compose project
name by setting `COMPOSE_PROJECT_NAME` in `.env` so the named volumes are reused.

Three named volumes retain database data, ORDS configuration, and the client trust
wallet. The command `podman compose down -v` destroys those volumes, including
your database and application state. Use it only for an intentional fresh reset.

If you reuse volumes from an installation that generated local passwords, retain
its original `.env`, including the local password entries. Those entries override
the demo defaults. Removing them does not reset the database or wallet passwords.

## Change IAM values or diagnose failures

To change IAM configuration, edit `.env` and run `podman compose up -d`. Compose
recreates the affected container, and startup reapplies DDS when the IAM values
change.

To inspect startup failures, run:

```bash
podman compose logs fusabase_db fusabase_ords
podman compose ps -a
```
