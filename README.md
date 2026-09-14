NetWatch

NetWatch is a defensive, terminal-based Linux network monitor for viewing local network activity in real time.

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

Required commands:

ss
ip
awk
sed
sort
date
mktemp
stty


ss is usually provided by iproute2.

Installation
git clone https://github.com/Mutasim0Hub/NetWatch.git
cd NetWatch
chmod +x netwatch.sh
./netwatch.sh


If process information is unavailable because of permissions:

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

Commands work directly without pressing Enter.

Configuration

Optional configuration file:

netwatch.conf


Example:

REFRESH_INTERVAL=2
LOG_DIR=logs
COLOR_ENABLED=1
PROTOCOL_FILTER=all
PORT_FILTER=


Supported protocols:

all
tcp
udp
tcp6
udp6


You can also specify another configuration file:

NETWATCH_CONFIG=/path/to/netwatch.conf ./netwatch.sh

Logs

Events are stored by default in:

logs/netwatch.log


NetWatch records network metadata such as endpoints, protocol, process, and PID.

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

Check the script syntax:

bash -n netwatch.sh


If the terminal looks incorrect after an interruption:

stty sane

Development

Before contributing:

bash -n netwatch.sh


Then manually verify the keyboard controls, network refresh, event detection, and clean exit behavior.