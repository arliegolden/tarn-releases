# Tarn downloads

Tarn is a chat app for you and your friends, with calls and screen sharing, on a server you run yourself.

The first release is not out yet. When it is, everything here gives you the newest version.

## The app

- [Mac](https://github.com/arliegolden/tarn-releases/releases/latest/download/Tarn-mac.zip)
- [Windows](https://github.com/arliegolden/tarn-releases/releases/latest/download/Tarn-windows.zip)
- [Linux](https://github.com/arliegolden/tarn-releases/releases/latest/download/Tarn-linux.tar.gz)

## Your own server

On a Mac or Linux machine with [Docker](https://docs.docker.com/get-docker/):

```bash
curl -fsSL https://raw.githubusercontent.com/arliegolden/tarn-releases/main/server.sh | sh
```

It asks for the address people will use, starts everything, and gives you a code that makes you the owner. Leave the address empty to try it on your own computer. Run the same line again to update; your messages, files and settings stay.

Everything is in `~/tarn-server`, with the settings in `.env` there.

## Versions

Every version, and what changed in it, is under [Releases](https://github.com/arliegolden/tarn-releases/releases).
