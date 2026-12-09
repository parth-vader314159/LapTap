# Notice

LapTap (formerly LidSense) is **based on LidTap by Yemcube** (https://github.com/yemcube/lidtap). LidTap's research — that
MacBook lid taps can be read from the built-in IMU and told apart by zone — and its public findings shaped this
project. LapTap is an independent implementation: no LidTap source code is included. LidTap is distributed
under the "LidTap License" (MIT plus credit and commercial-approval clauses); if you redistribute LapTap,
keep this credit, and check that licence before any commercial use.

The LidTap reference tap recordings used for benchmarking are **not** included in this repository.
`scripts/fetch-reference-data.sh` downloads them from the original project for local evaluation.

Sensor access builds on publicly documented community findings about the Apple silicon `AppleSPUHIDDevice`
IMU and lid-angle sensor (e.g. yamete, olvvier/apple-silicon-accelerometer, LidAngleSensor).
