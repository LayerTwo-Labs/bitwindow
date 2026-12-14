package daemon

import (
	"context"
	"errors"
	"fmt"
	stdlog "log"
	"net"
	"net/http"
	"time"

	"github.com/rs/zerolog"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
	walletrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/webgateway"
)

type webBackends struct {
	orch         *orchestrator.Orchestrator
	orchestrator rpc.OrchestratorServiceHandler
	wallet       walletrpc.WalletManagerServiceHandler
	errorLog     *stdlog.Logger
}

// listenWeb serves the browser UI on cfg.WebAddr until ctx ends. An empty WebAddr does nothing.
func listenWeb(ctx context.Context, cfg Config, b webBackends, log zerolog.Logger, errs chan<- error) error {
	if cfg.WebAddr == "" {
		return nil
	}
	token, err := webgateway.LoadOrCreateToken(cfg.DataDir)
	if err != nil {
		return err
	}
	handler, err := webgateway.New(webgateway.Options{
		Token:  token,
		WebDir: cfg.WebDir,
		API: webgateway.APIOptions{
			Orchestrator: b.orchestrator,
			Wallet:       b.wallet,
			EnforcerURL:  b.orch.EnforcerURL,
			ThunderAddr: func() (string, error) {
				thunder, ok := b.orch.Configs()["thunder"]
				if !ok || thunder.Port == 0 {
					return "", errors.New("thunder is not configured")
				}
				return thunder.RPCAddr(), nil
			},
			ErrorLog: b.errorLog,
		},
	})
	if err != nil {
		return fmt.Errorf("web gateway: %w", err)
	}

	lis, err := net.Listen("tcp", cfg.WebAddr)
	if err != nil {
		return fmt.Errorf("listen web %s: %w", cfg.WebAddr, err)
	}
	srv := &http.Server{
		Handler:           handler,
		ErrorLog:          b.errorLog,
		ReadHeaderTimeout: 10 * time.Second,
	}
	go func() {
		<-ctx.Done()
		_ = srv.Close()
	}()
	go func() {
		if err := srv.Serve(lis); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errs <- fmt.Errorf("serve web: %w", err)
		}
	}()
	log.Info().Str("url", webgateway.LoginURL(cfg.WebAddr, token)).Msg("serving web UI")
	return nil
}
