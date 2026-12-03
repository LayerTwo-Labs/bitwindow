package main

import (
	"errors"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/jessevdk/go-flags"
)

type Config struct {
	BitcoinCoreAddress     string `long:"bitcoincore.address" description:"host:port for connecting to Bitcoin Core" default:"localhost:38332"`
	BitcoinCoreCookie      string `long:"bitcoincore.cookie" description:"Path to Bitcoin Core cookie file"`
	BitcoinCoreRPCUser     string `long:"bitcoincore.rpcuser" description:"Username for Bitcoin Core RPC" default:"user"`
	BitcoinCoreRPCPassword string `long:"bitcoincore.rpcpassword" description:"Password for Bitcoin Core RPC" default:"password"`

	BitNamesAddress  string `long:"bitnames.url" description:"URL of the BitNames node; unset means no node, and an active slot reads as not monitored"`
	BitAssetsAddress string `long:"bitassets.url" description:"URL of the BitAssets node; unset means no node, and an active slot reads as not monitored"`
	ThunderAddress   string `long:"thunder.url" description:"URL of the Thunder node; unset means no node, and an active slot reads as not monitored"`
	ZsideAddress     string `long:"zside.url" description:"URL of the zSide node; unset means no node, and an active slot reads as not monitored"`
	CoinShiftAddress string `long:"coinshift.url" description:"URL of the CoinShift node; unset means no node, and an active slot reads as not monitored"`
	PhotonAddress    string `long:"photon.url" description:"URL of the Photon node; unset means no node, and an active slot reads as not monitored"`
	TruthcoinAddress string `long:"truthcoin.url" description:"URL of the Truthcoin node; unset means no node, and an active slot reads as not monitored"`

	EnforcerURL string `long:"enforcer.url" description:"URL for connecting to the enforcer server" default:"http://localhost:50051"`

	DisableFaucet         bool          `long:"faucet.disable" description:"Do not serve FaucetService, which spends from the node's wallet"`
	DisableValidatorProxy bool          `long:"enforcer.disable-proxy" description:"Do not proxy the enforcer's ValidatorService"`
	ExplorerCacheTTL      time.Duration `long:"explorer.cache-ttl" description:"Share ExplorerService answers between callers for this long; 0 disables" default:"5s"`

	Listen string `long:"listen" description:"serve API on this address:port" default:"localhost:8082"`
}

func readConfig() (Config, error) {
	var conf Config
	parser := flags.NewParser(&conf, flags.AllowBoolValues|flags.Default)

	if _, err := parser.Parse(); err != nil {
		return Config{}, err
	}

	if conf.BitcoinCoreCookie == "" && (conf.BitcoinCoreRPCPassword == "" || conf.BitcoinCoreRPCUser == "") {
		return Config{}, errors.New("no Bitcoin Core auth provided")
	}

	if conf.BitcoinCoreCookie != "" {
		cookie, err := os.ReadFile(conf.BitcoinCoreCookie)
		if err != nil {
			return Config{}, fmt.Errorf("read cookie file %q: %w", conf.BitcoinCoreCookie, err)
		}

		user, password, ok := strings.Cut(string(cookie), ":")
		if !ok || user == "" || password == "" {
			return Config{}, fmt.Errorf("unexpected cookie format in %q: expected user:password", conf.BitcoinCoreCookie)
		}

		conf.BitcoinCoreRPCUser = user
		conf.BitcoinCoreRPCPassword = password

	}

	return conf, nil
}
