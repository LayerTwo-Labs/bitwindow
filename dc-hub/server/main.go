package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"os/signal"
	"sync"
	"time"

	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/api/explorer"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/dial"
	validatordrpc "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/jsonrpc"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/server"
	coreproxy "github.com/barebitcoin/btc-buf/server"
	"github.com/jessevdk/go-flags"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
)

func main() {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()

	logger := zerolog.
		New(zerolog.NewConsoleWriter()).
		Level(zerolog.TraceLevel)

	zerolog.DefaultContextLogger = &logger

	if err := realMain(ctx); err != nil {
		cancel()

		// Error has been printed to the console!
		if _, ok := lo.ErrorsAs[*flags.Error](err); ok {
			os.Exit(1)
		}

		zerolog.Ctx(ctx).
			Fatal().
			Err(err).
			Msgf("main: got error: %T", err)
	}
}

func realMain(ctx context.Context) error {
	conf, err := readConfig()
	if err != nil {
		return err
	}

	proxy, err := coreproxy.NewBitcoind(
		ctx, conf.BitcoinCoreAddress,
		conf.BitcoinCoreRPCUser, conf.BitcoinCoreRPCPassword,
	)
	if err != nil {
		return fmt.Errorf("start core proxy: %w", err)
	}

	var validatorConnectLogOnce sync.Once
	validatorConnector := func(ctx context.Context) (validatordrpc.ValidatorServiceClient, error) {
		validatorConnectLogOnce.Do(func() {
			zerolog.Ctx(ctx).Info().Msgf("server: connecting to validator at %q", conf.EnforcerURL)
		})

		validator, err := dial.EnforcerValidator(ctx, conf.EnforcerURL)
		return validator, err
	}

	srv := server.New(ctx, proxy, &explorer.RpcClients{
		Thunder:   sidechainClient(conf.ThunderAddress),
		BitAssets: sidechainClient(conf.BitAssetsAddress),
		BitNames:  sidechainClient(conf.BitNamesAddress),
		Zside:     sidechainClient(conf.ZsideAddress),
		CoinShift: sidechainClient(conf.CoinShiftAddress),
		Photon:    sidechainClient(conf.PhotonAddress),
		Truthcoin: sidechainClient(conf.TruthcoinAddress),
	}, validatorConnector, server.Options{
		DisableFaucet:         conf.DisableFaucet,
		DisableValidatorProxy: conf.DisableValidatorProxy,
		ExplorerCacheTTL:      conf.ExplorerCacheTTL,
	})

	zerolog.Ctx(ctx).Info().Msgf("server: listening on %q", conf.Listen)

	errs := make(chan error)
	go func() {
		err := srv.Serve(ctx, conf.Listen)
		if errors.Is(err, http.ErrServerClosed) {
			return
		}
		errs <- err
	}()
	go func() {
		<-ctx.Done()

		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Second*1)
		defer cancel()

		srv.Shutdown(ctx)

		errs <- nil
	}()

	return <-errs
}

// sidechainClient returns nil for an unset URL: no node to ask. The sidechain
// nodes take no RPC auth.
func sidechainClient(url string) *jsonrpc.Client {
	if url == "" {
		return nil
	}
	return jsonrpc.NewClient(url, "", "")
}
