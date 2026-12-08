# Oracle Backend with Supabase APIs

Use this Podman Compose setup to try Oracle Backend with Supabase APIs locally.
It runs Oracle AI Database Free 23.26.3.0 and Oracle REST Data Services (ORDS)
26.3.1. On first startup, it installs the backend, configures Deep Data Security
(DDS) to enforce data access in the database, and enables a demo schema for your
first relational project.

Use this setup for local development and evaluation. It uses fixed demo
passwords and publishes its ports only on `127.0.0.1`.

## Before you begin

- Install Podman and a Compose provider such as Docker Compose. See
  [Podman Compose](https://docs.podman.io/en/stable/markdown/podman-compose.1.html).
- On macOS and Windows, create and start a
  [Podman machine](https://docs.podman.io/en/stable/markdown/podman-machine.1.html).
- Make sure you can pull the images from Oracle Container Registry and that your
  containers can reach your IAM identity domain over HTTPS.
- Make sure ports `1521`, `8080`, and `27017` are available and that no other
  containers use the names `fusbase-db-relational` or `fusabase-ords-relational`.
  Stopped containers also reserve their names.

## Prepare your IAM identity domain

DDS requires an Oracle Cloud Infrastructure Identity and Access Management
(OCI IAM) identity domain. In that domain, register and activate a database
resource application and a confidential client application for ORDS. Authorize
the ORDS client for the database application's scope and make the domain's
signing keys publicly available. ORDS uses the client credentials to request a
database access token. For setup steps, see Oracle's guide to
[configuring the IAM identity domain](https://docs.oracle.com/en/database/oracle/backend-with-supabase-apis/26.3/supab/installing-and-configuring.html#GUID-E15945E2-2A85-4B5B-8694-823A0DB46076).

## Configure the local stack

Clone or download this repository. From the directory that contains
[`compose.yml`](compose.yml), copy the environment template for a fresh setup.

```bash
cp .env.example .env
```

Open `.env` and fill in the four empty fields. Change the scope only if your
database application uses a different one.

| Field | Where to find the value |
| --- | --- |
| `IAM_DOMAIN_URL` | The **Domain URL** on the identity domain's details page, including `https://`. |
| `IAM_ORDS_CLIENT_ID` | The **Client ID** on the ORDS application's **OAuth configuration** page. |
| `IAM_ORDS_CLIENT_SECRET` | The **Client secret** on the same page. |
| `IAM_DATABASE_APP_ID` | The **Application ID** on the database application's **Details** page. This is separate from its OAuth **Client ID**. |
| `IAM_DATABASE_SCOPE` | The fully qualified database scope authorized for the ORDS client. The template uses `OracleDBDB_ACCESS_SCOPE`. |

Keep the single quotes around each value so Compose reads characters such as
`$` and `#` literally. If a value contains a single quote, escape it as `\'`.
Keep `.env` private and out of version control.

## Start the stack

From the repository directory, start the services in the background.

```bash
podman compose up -d
```

The first startup can take several minutes. Check the services and wait for
both `fusabase_db` and `fusabase_ords` to report `healthy`.

```bash
podman compose ps -a
```

To follow the setup logs while the services start, run the following command.
Press **Ctrl+C** to exit the log view. The services keep running.

```bash
podman compose logs -f fusabase_db fusabase_ords
```

## Sign in and create a project

1. Open the [ORDS landing page](http://localhost:8080/ords/_/landing) and select
   **Go** on the **Oracle Backend for Fusabase** tile.
2. Enter the demo schema path and credentials.

   | Sign-in field | Value |
   | --- | --- |
   | Schema path | `testuser` |
   | Username | `TESTUSER` |
   | Password | `testpwd` |

3. On the **Oracle Backend with Supabase APIs** card, select **Create project**.
   Select **Yes, Deep Data Security is enabled**, then **Continue**.
4. Enter a project name and select **Set up using quickstart**. Keep the default
   authentication and storage selections, then select **Create Project**.

Open the project from the project list. To register a web app and connect it to
your project, follow [Adding Oracle Backend with Supabase APIs to Your Apps](https://docs.oracle.com/en/database/oracle/backend-with-supabase-apis/26.3/supab/adding-oracle-backend-supabase-apis-your-apps.html).

## Stop or reset the stack

To remove the containers and retain your database and ORDS configuration, run
`podman compose down`. To start again with the same data, run
`podman compose up -d` from the same directory with the same `.env` file.

If you move the installation to another directory, set `COMPOSE_PROJECT_NAME`
in `.env` to the original project name so Compose reuses the named volumes.
If a previous installation used custom local passwords, keep those entries in
`.env` when reusing its volumes. The persisted accounts and wallets still use
those passwords.

For a fresh start, `podman compose down -v` deletes the database data, ORDS
configuration, and client trust wallet, including all local projects and data.

## Troubleshoot startup

To find out which service failed and review its startup output, run the
following commands.

```bash
podman compose ps -a
podman compose logs fusabase_db fusabase_ords
```

If Compose reports a missing IAM value, check that `.env` is in the repository
directory and that all four required fields are filled in. If IAM rejects the
token request, verify that both applications are active and that the ORDS
client's credentials and authorized scope match `.env`.

After changing IAM values in `.env`, run `podman compose up -d` to apply the
changes. The ORDS startup script reapplies DDS with the updated values.

## Local settings

The host ports in [`compose.yml`](compose.yml) are listed here.

| Port | Service |
| --- | --- |
| `127.0.0.1:8080` | ORDS HTTP |
| `127.0.0.1:1521` | Oracle Database (`FREEPDB1`) |
| `127.0.0.1:27017` | MongoDB API port mapping |

The ORDS database pool connects over TCPS on internal port `2484` and validates
the database server certificate. The local TLS certificates expire after 365
days. The Compose file pins the Oracle images by digest.

| Account or purpose | Default password |
| --- | --- |
| Database administrator | `Welcome12345` |
| ORDS runtime | `Welcome12345` |
| Database encryption and TLS wallets | `Welcome12345` |
| `FUSABASE_DBA` | `baas` |

The repository includes the [database startup scripts](oracle/), the
[ORDS startup scripts](ords_entrypoint.d/), and the [health checks and setup helpers](scripts/).
