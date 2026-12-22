package orchestrator

import (
	"fmt"
	"regexp"
	"sync"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

// enforcerOldDBRefusal is the startup error of an enforcer whose validator
// database another release wrote. The enforcer wraps the text at 80 columns.
var enforcerOldDBRefusal = regexp.MustCompile(`validator[\s│|]+database[\s│|]+at[\s│|](?s:.+)[\s│|]is[\s│|]+incompatible`)

// enforcerWipeMu makes two starts after one refusal wipe one time.
var enforcerWipeMu sync.Mutex

// enforcerRefusedDB reports whether run exited on a validator database that
// another release wrote.
func enforcerRefusedDB(run *ManagedProcess) bool {
	return run != nil && run.Exited() && enforcerOldDBRefusal.MatchString(run.ExitDetails())
}

// wipeRefusedEnforcerDB deletes the validator database the last enforcer run
// refused. The enforcer builds it again from the local Core. The wallet stays.
func (o *Orchestrator) wipeRefusedEnforcerDB() error {
	enforcerWipeMu.Lock()
	defer enforcerWipeMu.Unlock()
	last := o.process.LatestRun("enforcer")
	if !enforcerRefusedDB(last) {
		return nil
	}
	if handled, _ := o.refusedRuns.Load("enforcer"); handled == last {
		return nil
	}
	if err := config.WipeEnforcerChainDataSync(config.NetworkFromString(o.CurrentNetwork()), o.log); err != nil {
		return fmt.Errorf("clear the old enforcer database: %w", err)
	}
	o.refusedRuns.Store("enforcer", last)
	o.log.Info().Msg("deleted an enforcer database another release wrote")
	return nil
}
