# AGENTS.md

Guidance for coding agents working in this repository. For what the PKI does
and how a person uses it, see [README.md](README.md); for running it under
systemd, [docs/Running-under-systemd.md](docs/Running-under-systemd.md).

English for code, comments, documentation and commit messages; German with the
maintainer unless asked otherwise.


## What this repository is

PKICLI is the thin command-line host of a public key infrastructure: X.509 and
ISO 15118-2/-20 certificates, CRLs and OCSP, a certificate transparency log,
EST, ACME, a JSON API, a web interface and a prompt. Almost all of the code
lives in **git submodules** under `libs/`; this repository mostly pins their
commits (gitlinks) and proves that they build and pass their tests together.

| Path | What it holds |
|---|---|
| `PKICLI/Program.cs` | the entry point: which program this is, and the PKI it makes. The switches, the banner and the prompt are WWCP_Node's |
| `PKICLI/PKICLI.csproj` | `net11.0`, `runtime-async=on`, server GC; **AssemblyName `cloud.charging.open.PKI`** |
| `libs/PKI/` | the PKI itself, its API, its commands, its web interface (`PKI/Frontend`) and its tests (`PKITests`) |
| `libs/WWCP_Node/` | what every node of the family shares: configuration, log, sign-in, SSH command line, certificate store, switches, banner, and the shared part of the web interface (`Frontend/src`) |
| `libs/Hermod/` | HTTP, TLS, SSH, DNS and the ACME server on the wire |
| `libs/Norn/`, `libs/Urdr/` | NTS / NTP, RFC 3161 time stamps |
| `libs/Styx/` | basics |
| `libs/MetrologicalCBOR.NET/`, `libs/COSE.NET/` | CBOR and SI units, which Styx needs; COSE, which `WWCP_CoreData` needs |
| `libs/TOTP.NET/` | the time-based one-time passwords, which Hermod needs beside it |
| `libs/WWCP_Core/` | only `WWCP_CoreData` is part of the solution |
| `.github/workflows/ci.yml` | every push: build, frontend checks, WWCP_Node and PKI tests on Windows and Debian, one real start |
| `.github/workflows/nightly.yml` | all tests of all libraries at the pinned gitlinks, then again, informational, with every submodule at its tip |
| `scripts/smoke-test.sh` | that real start, asked over HTTP and SSH |

Inside `libs/PKI/PKI/`:

| Path | What it holds |
|---|---|
| `Issuance/` | `PKIStore` (one partial class in several files: issuance, CSRs, revocation, PKCS#12), profiles, key algorithms, `ISO15118.cs`, and `BouncyCrypto.cs`, the bridge for Ed448 |
| `Enrollment/` | the settings of EST and ACME, PKCS#7, and the PKI as the issuer of Hermod's ACME server |
| `Revocation/`, `Transparency/` | CRLs and OCSP; the RFC 6962 log, its Merkle tree and precertificates |
| `HTTPAPI/` | the routes: `/api/v1/pki`, `/.well-known/est`, `/acme`, the registration authorities |
| `CommandLine/` | the commands beside the node's, at the console and over SSH |
| `PKIAccess.cs` | the resources and roles: who may do what |


## Where a change belongs

* A change to what the PKI does, its API, commands or web interface goes into
  **`libs/PKI`**; what every node has goes into `libs/WWCP_Node`, and what is on
  the wire into `libs/Hermod`. It is committed and pushed there first, and only
  then is the gitlink advanced here.
* This repository changes for `Program.cs`, the csproj and the solution, the
  workflows and scripts, README and docs, and gitlink bumps.
* PKI has no workflow of its own: it is built and tested here. A change to it
  is not checked by any CI before its gitlink is advanced.
* **The README here documents the PKI**, not the one in `libs/PKI`. A new
  route, command, switch or setting is written down here too.
* The submodules are checked out on `master`. Fetch and fast-forward before
  editing one: others work in them at the same time. Never move a gitlink
  backwards; `git merge-base --is-ancestor <old> <new>` says whether it would.
* `git submodule update` detaches HEAD. To put a clean submodule back to its
  pin and stay on `master`: `git -C libs/<X> reset --keep <pinned commit>`.


## Building and testing

.NET 11 SDK and Node 22 or newer (CI uses 24.x). The .NET build runs `npm ci`
and `npm run build` itself when their inputs changed and embeds the bundle;
`-p:SkipFrontendBuild=true` leaves that out.

```
dotnet build PKICLI.slnx --configuration Release
dotnet test  libs/PKI/PKITests/PKITests.csproj --configuration Release --no-build
dotnet test  libs/WWCP_Node/WWCP_Node_Tests/WWCP_Node_Tests.csproj --configuration Release --no-build
```

Build in Release before pushing, as CI does: some of the libraries treat
warnings as errors only there. The build is expected to have none.

The frontend's own checks, in `libs/PKI/PKI/Frontend`:

```
npm run typecheck
npm run typecheck:test
npm test
```

What the nightly runs, everything but the tests that ask the Internet:

```
dotnet test PKICLI.slnx --configuration Release --no-build --filter "TestCategory!=LiveDNS&TestCategory!=External&TestCategory!=LiveNetwork"
```

* **Run the .NET suites one after another, never several at once.** They start
  many servers and processes, and have brought the maintainer's machine down.
  PKITests take about 4 minutes, Hermod's 5 and WWCP_Node's 10: run them in the
  background, and while iterating only the tests of what changed.
* Advancing a gitlink asks for the whole set, not only for PKITests.
* Tests are NUnit. A test that waits for an effect on the server waits for it
  explicitly rather than assume an order or a time: most red nights were that.
* A bug is fixed together with a test that fails without the fix.
* The assembly is `PKICLI/bin/<Configuration>/net11.0/cloud.charging.open.PKI.dll`.
  `scripts/smoke-test.sh` and the systemd docs know it by that name.


## Rules to keep

* **Private keys and passwords go nowhere.** No answer, log line, exception or
  command says the password of a key; a CA's private key is handed out by no
  route. The PKI's commands take no password, since a command line keeps what
  is typed. What is said once on purpose - `root`'s password at the first
  start, a new key of an ACME external account binding - is said that once.
* **A CSR is untrusted.** Its key, its subject and, where asked for, its names
  are taken, and nothing else it asks for. Whatever is sent in - a CSR, an
  OCSP request, a JWS - ends in a 4xx or an error, never in an unhandled
  exception. .NET throws more than `CryptographicException` here:
  `ArgumentException`, and `NotSupportedException` for an algorithm it does not
  know.
* **.NET has no Ed448.** It goes through BouncyCastle in `BouncyCrypto.cs`, and
  only Ed448 does: no other key gets a second, more lenient reading there after
  .NET refused it.
* **Everything signed is in the transparency log first**, before it is kept
  anywhere else. A broken log means that nothing is signed.
* X.509, ISO 15118-2 and ISO 15118-20 are never mixed in one chain. The
  profiles are in the README's table; a certificate over the size limit of its
  edition is not made.
* In `PKIStore`, `gate` is taken before `ocspGate`, never the other way round.
* A new route or command asks for a permission of `PKIAccess.cs`, and a test
  asks it as somebody who does not have it. Only what whoever checks a
  certificate needs - CRLs, CA certificates, OCSP - is open to everybody.
* `accounts/`, `certificates/`, `logs/`, `pki/`, `ssh/`, `configuration.json`
  and `known-servers.json` are written beside the solution by a running PKI and
  hold keys and password hashes. They are ignored by git and stay so. Do not
  read, delete or commit them; start a PKI for a test on paths of its own, as
  `scripts/smoke-test.sh` does.
* `Directory.Build.props` stamps every assembly with its repository and commit
  and is the same across the family, but for `MetrologicalCBORProject` at its
  top. COSE.NET carries a MetrologicalCBOR.NET of its own; that property has
  the whole build take the one in `libs/`, so that there is one assembly of
  that name and not two.


## Package updates

* NuGet: keep the versions the same across the test projects.
* npm, in `libs/PKI/PKI/Frontend`: **TypeScript stays at 6.x** and with it
  ts-loader at 9.x, since version 10 asks for TypeScript 7; `@types/node`,
  where a frontend has it, does not go to 26. Everything else may move.
* `npm audit` is to find nothing. What a package below html-webpack-plugin
  holds back is raised by `overrides` in `package.json`; when one is no longer
  needed, take it out.
* After a new major version of a build tool, compare `dist/` with the one
  before and say what differs.


## Code style

* C#: the AGPL-3.0 header, `#region` per member, XML doc comments that explain
  *why*, named arguments aligned in columns, `String` / `Boolean` / `Int32`
  rather than the keywords. `Nullable` is on; fix a nullable warning rather
  than silence it. Follow the surrounding file.
* Comments in workflows, scripts and props files are explanatory prose. Keep
  that tone, and correct them when what they say no longer holds.
* Shell scripts are POSIX sh or bash, and run on Linux and in Git Bash.


## Commits and pushing

* Never commit or push unless the maintainer asks for it.
* Subjects are long, descriptive sentences. A gitlink bump names each submodule
  with its new short hash: `PKICLI: Hermod a009c447, PKI 139bee4 - ...`. The
  body says what was tested, at which pins, and with which result.
* Commits are signed.
* Every repository, this one and each submodule, has three remotes: `origin`
  (GitHub), `git1` and `git2`. Push to **all three**, the submodules first, so
  that no gitlink points to a commit a remote lacks. Before pushing a bump,
  check that each pinned commit is on all three: a merge made on GitHub is not
  on the mirrors by itself.
* Do not commit `bin/`, `obj/`, `node_modules/` or the frontend's `dist/`.


## Commands for the maintainer

The maintainer runs commands in Windows PowerShell 5.1. Commands handed to
them must be valid there: no `&&` / `||`, no `$(...)`, Windows paths, and
`git -C "D:\..."` instead of `cd`.
