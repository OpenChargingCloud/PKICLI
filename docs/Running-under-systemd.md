# Running the PKI under systemd

This guide installs the PKI on a Linux machine as a systemd service, in the
order the steps are done. What a node does differently when systemd starts it
is in the README of WWCP_Node,
[Running under systemd](../libs/WWCP_Node/README.md#running-under-systemd).
This page is about the PKI.

Started by systemd, the PKI has no prompt at the console. Its command line is
served over SSH alone, on port 22360. Bring your own SSH key to the first
start, as below, and you can type at it from the moment it runs.


## What it needs

- **To build it:** the .NET 11 SDK, Node.js 22 or newer (the web interface is
  built by npm and embedded into the binary) and a clone with its submodules,
  as in [Getting it](../README.md#getting-it). The machine you build on can be
  the Linux machine itself or any other one, since `--runtime linux-x64`
  publishes for Linux from Windows too.
- **To run it:** Linux with systemd, x64, and the .NET 11 runtime. If you
  publish with `--self-contained`, the runtime comes with the binary and
  nothing needs to be installed.
- **The ports:**
  - 2360: the web interface, the JSON API, EST and ACME.
  - 22360: SSH, the command line.
  - 2364: the registration authorities - a CSMS, say - over a WebSocket, where
    the `webSocketServer` section of the configuration switches it on
    (`"enabled": true`). Off by default.

  Open in the firewall what is to be reached from elsewhere.


## 1. Build and publish

On the build machine, publish into `/opt/pkicli`, or into a directory you copy
there:

```
dotnet publish PKICLI --configuration Release --runtime linux-x64 --output /opt/pkicli
```

`/opt/pkicli` holds nothing but the program. The service never writes there,
and an update replaces it as a whole.


## 2. Bring your SSH key

Copy your public key to the machine, where the unit can name it:

```
mkdir -p /etc/pkicli
cp you.pub /etc/pkicli/
```

It is read at the first start and becomes the key of the account `root`. With
it, no password and no private key is made up that would have to be fetched
from the machine afterwards.


## 3. Write the unit

`--systemd-unit` writes the unit instead of starting the PKI. The unit then
starts the PKI with the rest of the command line, as given here:

```
/opt/pkicli/cloud.charging.open.PKI --systemd-unit --any --authorize-ssh-key root=/etc/pkicli/you.pub > /etc/systemd/system/pkicli.service
systemctl daemon-reload
```

- **`--any`** lets the web interface and SSH listen on every address rather
  than the loopback alone. Without it they can be reached only from the
  machine itself, through an SSH tunnel or a proxy on the same machine. `--any`
  puts the sign-in on the network, and with it the private keys the PKI hands
  out: give it HTTPS, as below, or a proxy in front of it.
- **[`deploy/pkicli.service`](../deploy/pkicli.service)** is the unit as
  `--systemd-unit` writes it with no other switch: loopback only, no key.
  Copied to `/etc/systemd/system/` as it is, it works too.
- **Any switch of `--help`** can go on that line: `--port`, `--ssh-port`,
  `--https`, `--redirect-port` and the others. A port below 1024 gives the
  unit the one capability to bind it, and nothing more. Paths on that line are
  paths on the machine the unit is for, and are not looked at when the unit is
  written. Change the line, write the unit again and run
  `systemctl daemon-reload`.


## 4. Start it

```
systemctl enable --now pkicli
systemctl status pkicli
journalctl -u pkicli -f
```

`systemctl status` shows the PKI as `active (running)` once it listens,
because the unit is `Type=notify`. `journalctl -u pkicli -p warning` shows the
warnings alone.

Then sign in:

```
ssh -p 22360 root@127.0.0.1
```

From elsewhere, with `--any`, use the machine's name instead of `127.0.0.1`.
The banner in the journal prints the fingerprint of the PKI's SSH host key,
to compare with what `ssh` asks the first time.

**The web interface's password.** The first start makes up a password for
`root` and keeps it out of the journal. It is in
`/var/lib/pkicli/first-start.txt`, readable by root alone: read it once with
`sudo cat`, then remove the file. A first start without `--authorize-ssh-key`
puts a made-up private key in that file too. Replace it with your own key
(`sshKeys root add ...`, then `sshKeys root remove ...` over SSH).


## Where its files are

- **`/var/lib/pkicli`:** what the PKI keeps - its configuration, the accounts,
  every certificate **and the private keys of its CAs**, the transparency log,
  the CRLs, the logins of the registration authorities and its SSH host key.
  This is what to back up, and to keep as safe as the CAs themselves: a copy
  of it is a copy of every CA. It survives restarts and updates of the binary.
- **`/var/log/pkicli`:** its log files, one per day.
- **The journal:** everything it says while it runs.

The service runs as a user systemd makes up for it (`DynamicUser=yes`). That
user may write in those directories and nowhere else, and nobody but root may
read them (`StateDirectoryMode=0700`). With `DynamicUser=` the state directory
is really `/var/lib/private/pkicli`, and `/var/lib/pkicli` is a link to it.


## Reloading it

```
systemctl reload pkicli
```

reads again what the PKI keeps in files and may change while it runs, without
a restart and without a connection dropped: the certificate store of the node
- a renewed TLS certificate of the web interface is shown from then on -, the
connections of the registration authorities, the chains their port accepts,
and the log file, which is opened anew. `systemctl status` says `reloading`
until it is done. The configuration file is not read again; a changed port or
address takes `systemctl restart pkicli`.

The log files are one per day, named for the date, and the PKI never deletes
one. To keep, say, the last 90 days, let systemd-tmpfiles clean up the older
ones:

```
echo 'e /var/log/pkicli - - - 90d' > /etc/tmpfiles.d/pkicli.conf
```

Nothing needs to be reloaded for that: the file of the day is new every day.
Only a tool that renames the file the PKI is writing - logrotate with a rule
for `/var/log/pkicli` - needs `systemctl reload pkicli` afterwards, in its
`postrotate`, or the PKI goes on writing into the renamed file until midnight.


## HTTPS with certbot's certificate

The user of the service may not read `/etc/letsencrypt/live/`. Hand the
certificate and its key to the service with `LoadCredential=`, which systemd
copies for it at every start to `/run/credentials/pkicli.service/`.

Write the unit with those paths, although they are not there yet - they are
there while the service runs:

```
/opt/pkicli/cloud.charging.open.PKI --systemd-unit --any --https-cert /run/credentials/pkicli.service/fullchain.pem --https-key /run/credentials/pkicli.service/privkey.pem --redirect-port 80 --authorize-ssh-key root=/etc/pkicli/you.pub > /etc/systemd/system/pkicli.service
```

and give it the credentials in a drop-in of its own:

```
systemctl edit pkicli
```

```
[Service]
LoadCredential=fullchain.pem:/etc/letsencrypt/live/pki.example.org/fullchain.pem
LoadCredential=privkey.pem:/etc/letsencrypt/live/pki.example.org/privkey.pem
```

Then:

```
systemctl daemon-reload
systemctl restart pkicli
```

The web interface now speaks HTTPS on 2360, and port 80 sends browsers there;
the unit gives the PKI the capability for port 80 by itself. `--port 443`
puts it on the usual port. `--https-cert` names the certificate and its
intermediates, certbot's `fullchain.pem`; `--https` alone would take the
certificate store's TLS identity instead - a certificate this PKI signed for
itself will do - and the two do not go together.

`LoadCredential=` copies the files at a start, not at a reload: make
`systemctl restart pkicli` certbot's deploy hook. A TLS identity of the PKI's
own certificate store, renewed in the store, is shown after
`systemctl reload pkicli` instead.

Behind nginx or another proxy instead, keep the PKI on the loopback (no
`--any`) and name the proxy as trusted in the `web` section, as in
[Building and running it](../README.md#building-and-running-it).


## Socket activation

systemd can hold the ports of the PKI itself and hand them over when it starts
it. They are then open before the PKI is, and stay open while it restarts or
is updated: a registration authority or a station enrolling over EST that
connects meanwhile waits a moment instead of being refused. A port below 1024
needs no capability of the service this way.

`--systemd-socket` writes the `.socket` unit, with the same switches as the
service:

```
/opt/pkicli/cloud.charging.open.PKI --systemd-socket --any > /etc/systemd/system/pkicli.socket
systemctl daemon-reload
systemctl enable --now pkicli.socket pkicli.service
```

It has the ports of the command line - the web interface, SSH and the
redirect to HTTPS - and `ListenStream=2364`, the port of the registration
authorities. [`deploy/pkicli.socket`](../deploy/pkicli.socket) is the one
written with no other switch: the ports of the command line on the loopback,
2364 on every address.

That port and its address are the configuration file's, which is not there
when the unit is written, so the unit has their defaults. Where the
`webSocketServer` section says otherwise, change the line to match:

- **Another `port`:** that port instead of 2364.
- **An `address`:** `ListenStream=127.0.0.1:2364`, say. The socket systemd
  holds is the one the PKI listens on, whatever the file names.
- **Not `enabled`:** remove the line, or the journal warns at every start of
  a socket nobody takes, and a connection to it starts the PKI for nothing.

Each socket is taken by the listener of the PKI on the same port; one that no
listener takes is said as a warning in the journal. Without the `.socket`
unit, or with it stopped, the PKI binds its ports itself as before.


## Updating

Publish the new build over the old one and restart:

```
systemctl stop pkicli
dotnet publish PKICLI --configuration Release --runtime linux-x64 --output /opt/pkicli
systemctl start pkicli
```

With the `.socket` unit, a connection while the PKI is stopped starts it
again - in the middle of the publish. Publish beside the old build instead,
swap the directories and restart; the ports stay open throughout:

```
dotnet publish PKICLI --configuration Release --runtime linux-x64 --output /opt/pkicli.new
mv /opt/pkicli /opt/pkicli.old
mv /opt/pkicli.new /opt/pkicli
systemctl restart pkicli
rm -rf /opt/pkicli.old
```

What is in `/var/lib/pkicli` stays as it is. Write the unit again when the
command line changes, or when a new version's unit differs from
[`deploy/pkicli.service`](../deploy/pkicli.service). A drop-in made with
`systemctl edit` stays as well.


## When it does not start

`systemctl status pkicli` and `journalctl -u pkicli -n 50` say why. Exit codes
1 and 2 are not restarted: a command line or a configuration the PKI refused,
or a port that somebody else holds. Starting again would change none of them.
Fix what the journal names, then `systemctl restart pkicli`.

A crash is restarted after five seconds.
