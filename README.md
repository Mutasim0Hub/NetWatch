
# NetWatch

NetWatch is a defensive, terminal-based Linux network monitoring tool for viewing local network activity in real time. It is designed to provide visibility into TCP/UDP connections, listening ports, network interfaces, and detected network events through an interactive terminal interface.

## Features

- Live terminal monitoring without screen duplication or flickering
- Monitoring of TCP/UDP connections and listening ports
- Display of network interfaces and local IPv4/IPv6 addresses
- Detection of new and closed connections and ports
- Display of process names and PIDs when available
- Protocol and port filtering
- Configurable refresh interval
- Recent network events and persistent logs
- Interactive keyboard controls
- Clean terminal restoration on exit

## Requirements

Linux and Bash are required.

Required system commands:

```bash
ss
ip
awk
sed
sort
date
mktemp
stty
```

**Note:** The `ss` command is usually provided by the `iproute2` package.

## Installation

```bash
git clone https://github.com/Mutasim0Hub/NetWatch.git
cd NetWatch
chmod +x netwatch.sh
```

## Usage

Run NetWatch:

```bash
./netwatch.sh
```

If process information is unavailable because of permission restrictions, run it with elevated privileges:

```bash
sudo ./netwatch.sh
```

## Keyboard Controls

NetWatch provides an interactive terminal interface with the following keyboard shortcuts:

| Key | Action |
|-----|--------|
| M | Monitor |
| C | Connections |
| P | Listening ports |
| I | Interfaces |
| F | Filters |
| R | Refresh interval |
| L | Logs |
| Q | Quit |
| Ctrl+C | Quit |

**Note:** Keyboard commands work directly without pressing Enter.

## Configuration

NetWatch supports an optional configuration file:

```text
netwatch.conf
```

Example configuration:

```bash
REFRESH_INTERVAL=2
LOG_DIR=logs
COLOR_ENABLED=1
PROTOCOL_FILTER=all
PORT_FILTER=
```

### Supported Protocols

- `all`
- `tcp`
- `udp`
- `tcp6`
- `udp6`

You can also specify a custom configuration file using the `NETWATCH_CONFIG` environment variable:

```bash
NETWATCH_CONFIG=/path/to/netwatch.conf ./netwatch.sh
```

## Logs

Network events are stored by default in:

```text
logs/netwatch.log
```

NetWatch records network metadata, including:

- Endpoints
- Protocol
- Process name
- PID

**Privacy Note:** NetWatch does not collect packet contents, credentials, or passwords.

## Security Notes

NetWatch is designed for defensive monitoring of the local machine.

It does not perform:

- Remote scanning
- Packet injection
- Credential collection
- Packet capture
- Connection blocking
- Remote probing

## Troubleshooting

Check the script syntax:

```bash
bash -n netwatch.sh
```

If the terminal looks incorrect after an interruption, restore the terminal settings:

```bash
stty sane
```

If process information is unavailable, try running NetWatch with elevated permissions:

```bash
sudo ./netwatch.sh
```

## Development

Before contributing, check the script syntax:

```bash
bash -n netwatch.sh
```

Then manually verify the following:

- Keyboard controls
- Network refresh
- Event detection
- Clean exit behavior

## Project Status

- Real-time local network monitoring
- TCP/UDP connection and listening port monitoring
- Network interface and IP address display
- Network event detection
- Process and PID identification when available
- Protocol and port filtering
- Configurable refresh intervals
- Persistent event logging
- Interactive terminal controls
- Safe terminal restoration on exit
