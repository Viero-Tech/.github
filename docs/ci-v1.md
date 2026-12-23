# Shared CI workflows, version 1

Audience: engineers wiring a repository to the organization's shared CI.

This repository publishes one reusable workflow per stack. A repository calls one of them from a small `ci.yml` and gets lint, typecheck, build, tests, a dependency audit, secret and code scanning, and one aggregated check, `ci / ci-summary`, that branch protection requires.

| Workflow | Stack |
|---|---|
| `ci-nestjs.yml` | Node + TypeScript backend (NestJS or similar), pnpm |
| `ci-nextjs.yml` | Node + TypeScript frontend (Next.js or similar), pnpm |
| `ci-prisma.yml` | Repository that owns a Prisma schema and its migrations, pnpm |
| `ci-python.yml` | Python service, pip and requirements files |
| `ci-flutter.yml` | Flutter app or package |
| `pr-policy.yml` | Closes pull requests that skip the promotion path |
| `security.yml` | Secret scan (gitleaks) and code scan (Semgrep CE); called by every `ci-*.yml`, and directly for a weekly full scan |

The older `reusable-ci-*.yml` files are frozen and kept only for callers that have not moved yet.

## Calling a workflow

```yaml
name: ci
on:
  pull_request:
    branches: [dev, staging, prod]
concurrency:
  group: ci-${{ github.event.pull_request.number }}
  cancel-in-progress: true
permissions:
  contents: read
  packages: read
jobs:
  ci:
    uses: Viero-Tech/.github/.github/workflows/ci-nestjs.yml@v1
    with:
      prisma: true
      database: postgres
      migrate-script: db:migrate
```

- Name the job `ci`. The required check is then `ci / ci-summary`.
- Do not add `paths-ignore`. A pull request that changes only Markdown files or `docs/` finishes in seconds with a green check.
- Set `concurrency` in the caller. The shared workflows define none, because a concurrency group inside a reusable workflow is evaluated in the caller's context and would cancel sibling calls.
- Grant `contents: read` and `packages: read`. A reusable workflow cannot raise permissions above what the caller grants.

## What the repository must provide

| Stack | File | Example |
|---|---|---|
| Node stacks | `.nvmrc` in the working directory or any parent | `22` |
| Node stacks | `packageManager` in the `package.json` next to `pnpm-lock.yaml` | `"packageManager": "pnpm@10.28.1"` |
| Node stacks | `pnpm-lock.yaml` in the working directory or any parent | |
| Python | `.python-version` in the working directory or any parent | `3.11` |
| Python | `requirements.txt` and `requirements-dev.txt` (ruff, pytest, and mypy when enabled, pinned) | `ruff==0.17.0` |
| Flutter | `pubspec.yaml` in the working directory; the exact SDK version as the `flutter-version` input | `3.35.7` |

When a file is missing, the `preflight` job fails at once with a message that names the file to add.

In a pnpm workspace, point `working-directory` at the package. Install runs where the lockfile is; every other command runs in the package.

## Jobs

| Job | nestjs | nextjs | prisma | python | flutter |
|---|---|---|---|---|---|
| `preflight` | toolchain files, inputs, changed files | same | same | same | same |
| `branch-policy` | promotion source check | same | same | same | same |
| `lint` | `eslint . --max-warnings=N` | same | `prisma format --check` | `ruff check .` | `flutter analyze` |
| `typecheck` | `tsc --noEmit` | same | `prisma validate` | `mypy` (opt-in) | covered by `flutter analyze` |
| `build` | `pnpm run build` | same, with `build-env` | | | |
| `test` | `test:ci` script, else `test` | same | migrations applied to an empty database, then compared with the schema | `pytest` | `flutter test` |
| `e2e` | opt-in script, services available | opt-in script | | | |
| `contract` | opt-in script, services available | opt-in script | | | |
| `audit` | `pnpm audit --audit-level=high` when the PR changes the lockfile | same | same | `pip-audit` when the PR changes a requirements file | |
| `security` | gitleaks on the pull request's commits, Semgrep on its changed files | same | same | same | same (Semgrep finds no Dart file and is skipped) |
| `ci-summary` | the required check | same | same | same | same |

With `prisma: true`, `prisma generate` runs after install in every Node job that runs code, so lint, typecheck, build and tests see the generated client.

### ci-summary

`ci-summary` runs after every other job, whatever their result, and fails when:

- any job failed or was cancelled;
- a job was skipped although it is switched on. A skip is accepted only for a job switched off by its input, for every code job on a docs-only change, and for `audit` when the lockfile or requirements did not change.

`security` runs on a docs-only change too. In `report` mode it passes whatever it finds, so it does not change the result of `ci-summary` until a repository or a later release sets `block`.

Its output `failed-jobs` lists the jobs that caused a failure.

### branch-policy

On a pull request, `branch-policy` fails when the head branch is not the promotion source of the base branch. The default rules are `staging:dev,prod:staging`: `staging` accepts only `dev`, `prod` accepts only `staging`. Other bases have no rule. An organization owner can still merge such a pull request as a hotfix through the ruleset bypass.

## Inputs

Every `ci-*.yml` also takes `secret-scan` and `code-scan` (`off`, `report` or `block`, default `report`); see [Security scans](#security-scans).

### ci-nestjs.yml

| Input | Type | Default | Purpose |
|---|---|---|---|
| `working-directory` | string | `.` | Package to check |
| `prisma` | boolean | `false` | Run `prisma generate` before lint, typecheck, build and tests |
| `build` | boolean | `true` | Run `pnpm run build` |
| `test` | boolean | `true` | Run unit tests. Zero tests fail the job unless this is `false` |
| `e2e` | boolean | `false` | Run the e2e job |
| `e2e-script` | string | `test:e2e` | Script the e2e job runs |
| `contract` | boolean | `false` | Run the contract job |
| `contract-script` | string | `contract` | Script the contract job runs |
| `lint-max-warnings` | string | `0` | ESLint warning budget |
| `database` | string | `none` | `none`, `postgres` (16) or `postgis` (16 + 3.5) service for test, e2e and contract |
| `database-image` | string | | Replaces the default database image |
| `database-port` | string | `5432` | Host port of the database service |
| `database-name` | string | `ci` | Database created in the service |
| `database-password` | string | `postgres` | Password of the `postgres` user, CI only |
| `redis` | boolean | `false` | Redis service for test, e2e and contract |
| `migrate-script` | string | | Script run before test, e2e and contract |
| `node-options` | string | | `NODE_OPTIONS` for lint, test, e2e and contract; lint uses `--max-old-space-size=4096` when empty |
| `env` | string | | Non-secret `KEY=value` lines exported to build, test, e2e and contract. CI-only values; the workflow refuses names it sets itself (`DATABASE_URL`, `REDIS_URL`, `NODE_OPTIONS`, `NODE_AUTH_TOKEN`, `CI`, `PATH`, `GITHUB_*`, `RUNNER_*`, `ACTIONS_*`) |
| `branch-rules` | string | `staging:dev,prod:staging` | Promotion sources |
| `timeout-minutes` | number | `15` | Timeout of each job except e2e |
| `e2e-timeout-minutes` | number | `30` | Timeout of the e2e job |

With a database, test, e2e and contract see `DATABASE_URL=postgresql://postgres:<password>@localhost:<port>/<name>`. With Redis, they see `REDIS_URL=redis://localhost:6379`.

### ci-nextjs.yml

Same as `ci-nestjs.yml` without the database, Redis and `migrate-script` inputs, plus:

| Input | Type | Default | Purpose |
|---|---|---|---|
| `build-env` | string | | Non-secret `KEY=value` lines exported to the build job |

`NEXT_TELEMETRY_DISABLED=1` is set for every job.

### ci-prisma.yml

| Input | Type | Default | Purpose |
|---|---|---|---|
| `working-directory` | string | `.` | Package holding the schema |
| `schema-path` | string | `prisma/schema.prisma` | Schema file or schema directory, relative to `working-directory` |
| `test` | boolean | `true` | Run the migration check |
| `database` | string | `postgres` | `postgres` or `postgis` |
| `database-image` | string | | Replaces the default database image |
| `branch-rules` | string | `staging:dev,prod:staging` | Promotion sources |
| `timeout-minutes` | number | `15` | Timeout of each job |

Prisma 6 and Prisma 7 are supported. On Prisma 7, `migrate deploy` and the drift check read the datasource from `prisma.config.ts`, which must take its URL from `DATABASE_URL`.

### ci-python.yml

| Input | Type | Default | Purpose |
|---|---|---|---|
| `working-directory` | string | `.` | Project to check |
| `requirements-file` | string | `requirements.txt` | Runtime requirements |
| `dev-requirements-file` | string | `requirements-dev.txt` | Tooling requirements |
| `mypy` | boolean | `false` | Run mypy with the repository's configuration |
| `test` | boolean | `true` | Run pytest. No tests collected is a failure |
| `branch-rules` | string | `staging:dev,prod:staging` | Promotion sources |
| `timeout-minutes` | number | `15` | Timeout of each job |

### ci-flutter.yml

| Input | Type | Default | Purpose |
|---|---|---|---|
| `flutter-version` | string | required | Exact Flutter SDK version |
| `working-directory` | string | `.` | Directory holding `pubspec.yaml` |
| `test` | boolean | `true` | Run `flutter test` |
| `branch-rules` | string | `staging:dev,prod:staging` | Promotion sources |
| `timeout-minutes` | number | `15` | Timeout of each job |
| `setup-script` | string | empty | Bash script run in lint and test before `flutter pub get`, relative to `working-directory`, for generated code the repository does not commit |
| `api-spec-repository` | string | empty | Backend repository (`owner/name`) the app's API client is generated from. Empty skips the `api-spec` job |
| `api-spec-ref` | string | empty | Backend branch, tag or SHA. Empty uses the pull request's base branch, so a pull request into `dev` builds against the backend's `dev` |
| `api-spec-path` | string | empty | Path of an OpenAPI document committed in `api-spec-repository`. When set, the job copies that file and skips pnpm and `openapi:spec` |
| `api-spec-node-version` | string | `24` | Node.js version for the backend's `openapi:spec` script |
| `api-spec-pnpm-version` | string | empty | pnpm version for the backend. Empty reads the backend's `packageManager` pin |

| Secret | Required | Purpose |
|---|---|---|
| `git-ssh-key` | no | Private SSH key for the private git dependencies in `pubspec.yaml` (`url: git@github.com:<owner>/<repo>.git`), such as a read-only deploy key on the dependency repository. Lint and test load it before `flutter pub get`; without it every git dependency must be public. Actions secrets do not reach Dependabot pull requests: store the same name as a Dependabot secret too |
| `api-spec-ssh-key` | with a private `api-spec-repository` | Private SSH key that can read `api-spec-repository`, such as a read-only deploy key on it. Store it as a Dependabot secret too |

```yaml
jobs:
  ci:
    uses: Viero-Tech/.github/.github/workflows/ci-flutter.yml@v1
    with:
      flutter-version: '3.44.8'
    secrets:
      git-ssh-key: ${{ secrets.GIT_DEPENDENCY_DEPLOY_KEY }}
```

**API client generated from a backend.** With `api-spec-repository` set, the `api-spec` job checks out
the backend, runs `pnpm install --frozen-lockfile` and then `pnpm run openapi:spec <file>`, and passes the
OpenAPI document to lint and test as an artifact. The setup script finds it at `$API_SPEC_FILE` and
generates the client from it. The backend's contract is the `openapi:spec` script: it writes the
document to the path given as its first argument, without a database or other runtime services.

```yaml
    with:
      flutter-version: '3.38.10'
      setup-script: scripts/ci_setup.sh
      api-spec-repository: Viero-Tech/example-be
    secrets:
      api-spec-ssh-key: ${{ secrets.EXAMPLE_BE_DEPLOY_KEY }}
```

**API client generated from a committed document.** A backend that commits its OpenAPI document, and
whose own CI fails when the committed file is stale, needs no build here: set `api-spec-path` to the
file's path in the backend. The job copies it and skips Node.js, pnpm and `openapi:spec`, so the
backend's private packages and scripts are never installed.

```yaml
    with:
      flutter-version: '3.44.8'
      setup-script: scripts/ci_setup.sh
      api-spec-repository: Viero-Tech/example-be
      api-spec-path: openapi/openapi-driver.json
    secrets:
      api-spec-ssh-key: ${{ secrets.EXAMPLE_BE_DEPLOY_KEY }}
```

### pr-policy.yml

```yaml
name: pr-policy
on:
  pull_request:
    types: [opened, reopened, edited]
    branches: [staging, prod]
permissions:
  contents: read
  pull-requests: write
jobs:
  policy:
    uses: Viero-Tech/.github/.github/workflows/pr-policy.yml@v1
    secrets:
      membership-token: ${{ secrets.ORG_MEMBERSHIP_READ_TOKEN }}
```

| Input or secret | Default | Purpose |
|---|---|---|
| `branch-rules` | `staging:dev,prod:staging` | Promotion sources |
| `owner-logins` | | Comma-separated logins treated as owners when no token is passed |
| `membership-token` (secret) | | Token that can read organization membership; an author with role `admin` is an owner |

A pull request whose head is not the promotion source of its base is closed with a comment, unless its author is an organization owner. `GITHUB_TOKEN` cannot read organization membership, so pass `membership-token` or `owner-logins`; with neither, the job fails and closes nothing. An `edited` event is acted on only when the base branch changed.

### build.yml

Builds a service image once for `linux/amd64` and pushes the same digest to Artifact Registry and to ECR, then signs each digest with Cosign (keyless) and attests an SPDX SBOM. On ECR the SBOM attestation bundle is stored as the tagged artifact `<image>:sha256-<digest hex>.spdx.sigstore` (no OCI subject), so admission checks do not read it; verify it with `cosign verify-blob-attestation --bundle <file> --type spdxjson --digest <hex> --digestAlg sha256` and the build identity. A service with a migration stage gets its migration image built and pushed first.

```yaml
name: build
on:
  push:
    branches: [staging, prod]
permissions:
  contents: read
  id-token: write
jobs:
  build:
    uses: Viero-Tech/.github/.github/workflows/build.yml@v1
    with:
      image: idp-be
      target: production
      migrate-target: migrator
```

| Input | Default | Purpose |
|---|---|---|
| `image` | required | Service name from `products.yaml`; the image is `viero/<image>` in both registries |
| `target` | | Dockerfile stage of the app image; empty builds the last stage |
| `migrate-target` | | Dockerfile stage of the migration image; empty builds none |
| `ar-migrate-image` | `<image>-migrator` | Artifact Registry name of the migration image (ECR uses `viero/<image>-migrate`) |
| `dockerfile` | `Dockerfile` | Path of the Dockerfile |
| `image-scan` | `report` | Grype on the SBOMs: `off`, `report` or `block` |

| Secret | Purpose |
|---|---|
| `npm-token` | Optional. Mounted into both builds as the BuildKit secret `NODE_AUTH_TOKEN` (never a layer or a build arg), for Dockerfiles that install private packages from GitHub Packages. Pass `${{ secrets.GITHUB_TOKEN }}` and grant `packages: read` in the caller: the build job has no permissions block of its own, so its token carries exactly the caller's grants |

Every build also receives `--build-arg GIT_SHA=<short sha>`; a Dockerfile without `ARG GIT_SHA` ignores it.

Outputs: `app-digest`, `migrate-digest`.

**Vulnerability scan.** After Syft writes the SBOMs, Grype reads them (`grype sbom:<file> --only-fixed --fail-on critical`), so no image is pulled a second time. Vulnerabilities without a fix are ignored. In `report` mode the job summary lists the counts and every CRITICAL vulnerability with its fixed version, and the build goes on. In `block` mode a CRITICAL vulnerability with a fix fails the job before the SBOM is attested: the image is already pushed and signed, but the ops bumps refuse a digest without a verified SBOM, so it is not deployed. To accept a vulnerability, list it in the repository's `.grype.yaml` (`ignore:` with `- vulnerability: <id>`), where the exception is reviewed. Grype is pinned by version and SHA-256 like Cosign, Syft and ORAS; its vulnerability database is downloaded on each run.

| Registry | Tags |
|---|---|
| Artifact Registry | `<branch>-<UTC yyyymmddHHMMSS>-<short sha>` and `<branch>-<short sha>`, as before |
| ECR | `<branch>-<UTC yyyymmddHHMMSS>-<short sha>` only (ECR tags are immutable) |

Rules the workflow enforces:

- It runs on `push` to a branch only. `workflow_dispatch`, pull requests and tag pushes fail, so a rebuild is a new commit.
- It builds the pushed commit (`github.sha`) and has no ref, sha or checkout input; the selftest fails if one is added.
- The ECR push role `viero-staging/ecr-push-<repo>` trusts only the repository's deploy branches from `products.yaml` and only this workflow at a `v1` tag. A caller on another branch, or a call to `@main`, fails at the AWS login step.
- Image signatures name this workflow at its `v1` tag, the calling repository, its branch and the `push` trigger; the AWS staging image checks accept nothing else.

## Security scans

`security.yml` runs gitleaks (secrets) and Semgrep CE (unsafe code) with free tools only. Every `ci-*.yml` calls it as the job `security`, so a repository on the shared CI needs no change to get both scans on each pull request. Its check is `ci / security / scan`; `ci-summary` counts it like any other job.

| Input (on every `ci-*.yml`) | Default | Purpose |
|---|---|---|
| `secret-scan` | `report` | gitleaks: `off`, `report` or `block` |
| `code-scan` | `report` | Semgrep: `off`, `report` or `block` |

- `report` lists findings in the job summary and as warnings on the pull request, and never fails the job, not even when the tool could not run.
- `block` fails the job on any secret (gitleaks) or on a new finding of severity `ERROR` (Semgrep), and when the scan could not run.
- `off` skips the scan. With both off the job does not start.

**What a pull request scans.** gitleaks reads the commits between the base branch and the pull request head, so a secret that was added and removed again inside the pull request is still found. Semgrep runs with `--baseline-commit` on the base commit: it scans the JavaScript, TypeScript and Python files the pull request changes and reports only findings the base does not have. When no such file changed, Semgrep is not installed. A documentation-only pull request still gets the secret scan.

**Privacy.** gitleaks always runs with `--redact`; the log and the summary carry rule, file, line, commit and fingerprint, never the value. Semgrep runs without a login, with metrics off, on the open-source engine only; its one network call downloads the rule packs.

**Rule packs.** `p/typescript` (also covers JavaScript), `p/nodejs`, `p/react`, `p/python` and `p/owasp-top-ten`, from the Semgrep registry. The direct caller below can pass another list as `semgrep-config`.

### False positives

| Tool | Where | How |
|---|---|---|
| gitleaks | `.gitleaksignore` | One fingerprint per line, copied from the job summary (`<commit>:<file>:<rule>:<line>`) |
| gitleaks | `.gitleaks.toml` | Allowlist a path or a pattern, see below |
| gitleaks | the line itself | A trailing `gitleaks:allow` comment |
| Semgrep | the line itself | `// nosemgrep: <rule id>` (`# nosemgrep: <rule id>` in Python), with the reason |
| Semgrep | `.semgrepignore` | Paths Semgrep should not read, such as generated code |

A repository's `.gitleaks.toml` must keep the default rules and may only add allowlists. The scan refuses a file without `[extend] useDefault = true` or with `disabledRules`:

```toml
[extend]
useDefault = true

[[allowlists]]
description = "Test fixtures hold made-up credentials"
paths = ['''^test/fixtures/''']

[[allowlists]]
description = "Placeholder values in the example environment file"
targetRules = ["generic-api-key"]
regexTarget = "line"
regexes = ['''=\s*(changeme|example|placeholder)\b''']
```

A pull request that changes `.gitleaks.toml`, `.gitleaksignore` or `.semgrepignore` gets a warning on that file, so the reviewer sees that the pull request widens what the scans ignore.

### Weekly full scan

Called directly, outside a pull request, `security.yml` scans the whole git history (gitleaks) and the whole tree (Semgrep). The run on the default branch also fills the tool cache that pull requests read.

```yaml
name: security-weekly
on:
  schedule:
    - cron: '17 3 * * 1'
  workflow_dispatch:
permissions:
  contents: read
jobs:
  security:
    uses: Viero-Tech/.github/.github/workflows/security.yml@v1
```

| Input | Default | Purpose |
|---|---|---|
| `secret-scan`, `code-scan` | `report` | As above |
| `scope` | `auto` | `auto` (changes on a pull request, full otherwise), `changes` or `full` |
| `semgrep-config` | the five packs above | Registry rule packs, space separated |
| `timeout-minutes` | `10` | Timeout of the scan job |

### Tool versions

gitleaks is a release binary pinned by version and SHA-256 in `security.yml`, cached and checked on every run. Semgrep CE ships on PyPI only: `SEMGREP_LOCK` in `security.yml` pins Semgrep and each of its dependencies to one wheel by SHA-256, and pip installs offline from the cached wheels with `--require-hashes`. To bump Semgrep, run `.github/selftest/make-semgrep-lock.sh <version>`, replace the block with its output, and set `SEMGREP_VERSION` and `SEMGREP_LOCK_DATE`.

## Releases

1. Every change arrives by pull request. The `selftest` workflow runs actionlint, unit tests for the shell logic, and each shared workflow against the fixtures in `.github/fixtures` (pass, fail-lint, fail-type, fail-test, and a run with jobs switched off; the security scans run on the two `pass` fixtures of ci-nestjs and ci-python and are switched off on the others). Its check is `ci / ci-summary`.
2. After merge to `main`, canary repositories call `@main`.
3. When the canaries stay green, tag the merge commit with an immutable `vX.Y.Z` and move `v1` to it:

   ```sh
   git tag -a v1.0.0 -m "v1.0.0" <commit>
   git tag -f v1 v1.0.0
   git push origin v1.0.0
   git push --force origin v1
   ```

4. Callers use `@v1`. A caller that needs a fixed version uses `@vX.Y.Z`.
5. A breaking change (a removed or renamed input, a new required file, a changed check name) is released as `v2` and adopted by pull request in each repository. `v1` keeps receiving fixes.

Tags are protected by a ruleset: only maintainers of this repository create or move them, and `vX.Y.Z` tags are never moved or deleted.
