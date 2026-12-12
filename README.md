NetWatch

<p align="center">
<strong>A Defensive, Real-Time Linux Network Monitor</strong>
</p>

<p align="center">
A defensive, terminal-based Linux network monitor for viewing local network activity in real time.
</p>

Features
Live terminal monitoring without screen duplication or flickering.
TCP/UDP connections and listening ports.
Network interfaces and local IPv4/IPv6 addresses.
Detects new and closed connections and ports.
Shows process names and PIDs when available.
Protocol and port filtering.
Configurable refresh interval.
Recent events and persistent logs.
Interactive keyboard controls.
Clean terminal restoration on exit.
Requirements

Linux and Bash are required.

Required Commands
text
ss
ip
awk
sed
sort
date
mktemp
stty


Note: ss is usually provided by iproute2.

Installation

Clone the repository:

bash
git clone https://github.com/Mutasim0Hub/NetWatch.git
cd NetWatch


Make the script executable:

bash
chmod +x netwatch.sh


Run NetWatch:

bash
./netwatch.sh


If process information is unavailable because of permissions:

bash
sudo ./netwatch.sh

Controls
Key	Action
M	Monitor
C	Connections
P	Listening ports
I	Interfaces
F	Filters
R	Refresh interval
L	Logs
Q	Quit
Ctrl+C	Quit

Note: Commands work directly without pressing Enter.

Configuration

Optional configuration file:

text
netwatch.conf

Example
bash
REFRESH_INTERVAL=2
LOG_DIR=logs
COLOR_ENABLED=1
PROTOCOL_FILTER=all
PORT_FILTER=

Supported Protocols
Protocol	Description
all	All supported protocols
tcp	TCP
udp	UDP
tcp6	IPv6 TCP
udp6	IPv6 UDP
Custom Configuration File

You can specify another configuration file:

bash
NETWATCH_CONFIG=/path/to/netwatch.conf ./netwatch.sh

Logs

Events are stored by default in:

text
logs/netwatch.log


NetWatch records network metadata such as:

Endpoints
Protocol
Process name
PID

It does not collect packet contents, credentials, or passwords.

Security

NetWatch is designed for defensive monitoring of the local machine.

It does not perform:

Remote scanning
Packet injection
Credential collection
Packet capture
Connection blocking
Remote probing
Troubleshooting
Check Script Syntax
bash
bash -n netwatch.sh

Restore Terminal Settings

If the terminal looks incorrect after an interruption:

bash
stty sane

Development

Before contributing, check the script syntax:

bash
bash -n netwatch.sh


Then manually verify:

Keyboard controls
Network refresh
Event detection
Clean exit behavior

<p align="center">
<strong>NetWatch</strong>
</p>
