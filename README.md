# usercheck

A Bash script that checks a username across social, developer, media and gaming sites. No modules to install: it needs only Bash, standard tools and `curl` or `wget`.

## Features

- Check one username, several, or a list from a file
- Parallel requests with adjustable job count and timeout
- Filter by category: `dev`, `social`, `media`, `gaming`
- Export to CSV, JSON or plain text
- Optional HTTP proxy
- Add your own sites
- Interactive mode and a false-positive self-test

## Installation

```bash
git clone https://github.com/ouss4k/usercheck.git
cd usercheck
chmod +x usercheck.sh
```

## Usage

```bash
./usercheck.sh                            # interactive mode
./usercheck.sh john_doe jane              # several usernames
./usercheck.sh -f names.txt -o out.csv    # from a file, save as CSV
./usercheck.sh -c dev -F john_doe         # dev sites, found only
./usercheck.sh -T                         # self-test with a random name
```

| Option | Description | Default |
|---|---|---|
| `-f FILE` | Read usernames from a file | |
| `-c CAT` | Check one category | all |
| `-o FILE` | Save results (`.csv`, `.json`, other = text) | |
| `-j NUM` | Parallel checks | 10 |
| `-t SEC` | Timeout per request | 10 |
| `-p URL` | HTTP proxy | |
| `-s FILE` | Load custom sites | |
| `-F` | Show found accounts only | |
| `-T` | Self-test | |
| `-l` | List sites | |
| `-h` | Help | |

## Results

| Status | Meaning |
|---|---|
| `FOUND` | The response matched the rule for an existing account |
| `NOTFOUND` | No public profile was detected. This does not guarantee the name can be registered |
| `UNKNOWN` | Blocked, rate-limited, failed or unrecognized response |

## Custom sites

Add one site per line:

```
Name|category|check_URL|method|found_text|profile_URL|missing_text
```

`{}` is replaced by the username. Methods:

- `status`: 2xx means found, 404 or 410 means not found
- `has`: found only if the page contains `found_text`
- `missing`: not found if the page contains `found_text`
- `both`: requires `found_text` or `missing_text`, otherwise unknown

Example:

```
MySite|social|https://example.com/{}|status|||
```

## Limitations

- Sites change their pages and block automated requests, so results can be wrong. Verify important ones in a browser.
- Instagram, Facebook, Threads and LinkedIn are especially unreliable.
- Twitch checks depend on a third-party API (`api.ivr.fi`).
- Detection rules have not all been verified against the live sites.

## Responsible use

Use this tool only for lawful purposes, respect each site's terms of service, and do not use it to harass or track people. A matching username does not mean the accounts belong to the same person.
