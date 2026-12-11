package orchestrator

import (
	"os"
	"sync"
	"time"
)

// bitwindowdSighting caches the name check of the PID the bitwindowd PID file names.
type bitwindowdSighting struct {
	mu      sync.Mutex
	pid     int
	valid   bool
	started time.Time
}

// hostDaemon returns drivechaind itself, or the bitwindowd its PID file names.
// Neither sits in the process table, so a drain never stops them.
func (o *Orchestrator) hostDaemon(name string) (int, time.Time, bool) {
	switch name {
	case "drivechaind":
		return os.Getpid(), o.startedAt, true
	case "bitwindowd":
		return o.bitwindowd.find(o.pidManager)
	}
	return 0, time.Time{}, false
}

// find reads the bitwindowd PID file. The name check runs once per PID.
func (s *bitwindowdSighting) find(pids *PidFileManager) (int, time.Time, bool) {
	pid, err := pids.ReadPidFile("bitwindowd")
	if err != nil || pid <= 0 || !isPidAlive(pid) {
		return 0, time.Time{}, false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.pid != pid {
		s.pid, s.valid, s.started = pid, false, time.Time{}
		if pids.ValidatePid(pid, "bitwindowd") {
			s.valid = true
			s.started = time.Now()
			if age, err := processAge(pid); err == nil {
				s.started = s.started.Add(-age)
			}
		}
	}
	return pid, s.started, s.valid
}
