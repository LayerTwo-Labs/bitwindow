package orchestrator

import (
	"fmt"
	"path/filepath"
	"regexp"
	"strings"
	"sync"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

// enforcerLineWrap is what the enforcer puts into an error to wrap it at 80 columns.
var enforcerLineWrap = regexp.MustCompile(`[\s│|]+`)

// enforcerWipeMu makes two starts after one refusal wipe one time.
var enforcerWipeMu sync.Mutex

// enforcerRefusedDB reports whether run exited on the validator database of
// network, because another release wrote it.
func enforcerRefusedDB(run *ManagedProcess, network config.Network) bool {
	return run != nil && run.Exited() && refusesEnforcerDB(run.ExitDetails(), network)
}

func refusesEnforcerDB(details string, network config.Network) bool {
	text := enforcerLineWrap.ReplaceAllString(details, "")
	dir := filepath.Join(config.EnforcerChainDir(network), "validator") + string(filepath.Separator)
	return strings.Contains(text, "validatordatabaseat") &&
		strings.Contains(text, string(filepath.Separator)+dir) &&
		strings.Contains(text, "isincompatible")
}

// wipeRefusedEnforcerDB deletes the validator database the last enforcer run
// refused. The enforcer builds it again from the local Core. The wallet stays.
func (o *Orchestrator) wipeRefusedEnforcerDB() error {
	enforcerWipeMu.Lock()
	defer enforcerWipeMu.Unlock()
	network := config.NetworkFromString(o.CurrentNetwork())
	last := o.process.LatestRun("enforcer")
	if !enforcerRefusedDB(last, network) {
		return nil
	}
	if handled, _ := o.refusedRuns.Load("enforcer"); handled == last {
		return nil
	}
	if err := config.WipeEnforcerChainDataSync(network, o.log); err != nil {
		return fmt.Errorf("clear the old enforcer database: %w", err)
	}
	o.refusedRuns.Store("enforcer", last)
	o.log.Info().Msg("deleted an enforcer database another release wrote")
	return nil
}
