package api

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/encoding/protojson"
	"google.golang.org/protobuf/proto"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
)

var secretConfKeys = []string{
	"rpcuser", "rpcpassword", "rpcauth", "rpccookiefile", "rpccookieperms", "rpcbind", "rpcallowip",
	"datadir", "blocksdir", "walletdir", "wallet", "conf", "includeconf", "settings", "pid", "debuglogfile",
	"proxy", "onion", "torcontrol", "torpassword", "i2psam", "externalip", "zmqpubrawblock", "zmqpubhashtx",
	"main.datadir", "signet.rpcpassword",
}

func networkInfoConf() string {
	var b strings.Builder
	write := func(section string) {
		for _, key := range secretConfKeys {
			fmt.Fprintf(&b, "%s=SECRET-%s-%s\n", key, section, key)
		}
	}
	write("global")
	b.WriteString("addnode=global.peer:8333\n")
	for _, section := range []string{"main", "test", "signet", "regtest"} {
		fmt.Fprintf(&b, "[%s]\n", section)
		write(section)
		fmt.Fprintf(&b, "addnode=%s.peer:1\naddnode=%s.peer:2\nconnect=%s.connect:3\n", section, section, section)
	}
	b.WriteString("[signet]\nsignetchallenge=0014abcd\n")
	return b.String()
}

func networkInfo(t *testing.T, network config.Network, content string, private bool) *pb.GetBitcoinNetworkInfoResponse {
	t.Helper()
	h := &BitcoinConfHandler{conf: &config.BitcoinConfManager{
		Network:        network,
		Config:         config.ParseBitcoinConfig(content),
		HasPrivateConf: private,
	}}
	res, err := h.GetBitcoinNetworkInfo(context.Background(), &pb.GetBitcoinNetworkInfoRequest{})
	require.NoError(t, err)
	return res
}

func TestGetBitcoinNetworkInfoHoldsNoSecret(t *testing.T) {
	content := networkInfoConf()
	for _, network := range []config.Network{config.NetworkMainnet, config.NetworkECash, config.NetworkSignet, config.NetworkRegtest, config.NetworkTestnet} {
		res := networkInfo(t, network, content, true)
		binary, err := proto.Marshal(res)
		require.NoError(t, err)
		text, err := protojson.Marshal(res)
		require.NoError(t, err)
		for _, out := range [][]byte{binary, text} {
			require.NotContains(t, string(out), "SECRET", "network %s", network)
		}
		require.NotEmpty(t, res.Addnodes, "network %s", network)
	}
}

func TestGetBitcoinNetworkInfoReadsTheNetworkSection(t *testing.T) {
	res := networkInfo(t, config.NetworkSignet, networkInfoConf(), false)
	require.Equal(t, "signet", res.Network)
	require.False(t, res.HasPrivateConf)
	require.Equal(t, "0014abcd", res.SignetChallenge)
	require.Equal(t, []string{"signet.peer:1", "signet.peer:2"}, res.Addnodes)
	require.Equal(t, []string{"signet.connect:3"}, res.ConnectPeers)

	res = networkInfo(t, config.NetworkRegtest, networkInfoConf(), false)
	require.Empty(t, res.SignetChallenge)
	require.Equal(t, []string{"regtest.peer:1", "regtest.peer:2"}, res.Addnodes)
}

func TestGetBitcoinNetworkInfoFallsBackToGlobalPeers(t *testing.T) {
	res := networkInfo(t, config.NetworkSignet, "addnode=a:1\naddnode=b:2\nsignetchallenge=51\n[regtest]\naddnode=c:3\n", true)
	require.Equal(t, []string{"a:1", "b:2"}, res.Addnodes)
	require.Equal(t, "51", res.SignetChallenge)
	require.True(t, res.HasPrivateConf)
	require.Empty(t, res.ConnectPeers)
}

func TestGetBitcoinNetworkInfoWithNoConf(t *testing.T) {
	h := &BitcoinConfHandler{conf: &config.BitcoinConfManager{Network: config.NetworkRegtest}}
	res, err := h.GetBitcoinNetworkInfo(context.Background(), &pb.GetBitcoinNetworkInfoRequest{})
	require.NoError(t, err)
	require.Equal(t, "regtest", res.Network)

	_, err = (&BitcoinConfHandler{}).GetBitcoinNetworkInfo(context.Background(), &pb.GetBitcoinNetworkInfoRequest{})
	require.Error(t, err)
}
