package bitnames

import (
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bitnames/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/stretchr/testify/require"
	"net"
	"strconv"
	"testing"
)

func TestHandlerSendsTheMessage(t *testing.T) {
	server, params := recordParams(t, `null`)
	t.Cleanup(server.Close)
	host, port, err := net.SplitHostPort(server.Listener.Addr().String())
	require.NoError(t, err)
	portNum, err := strconv.Atoi(port)
	require.NoError(t, err)
	h := NewHandler(sidechain.NewJSONRPCProxy(host, portNum), nil)
	// An xpubkey and its public key: the first 32 bytes after the prefix.
	const xpub = "BNsXPub22twW2NG4VmK3BfBcRpA7esTWAxzs86Kccx2ojXmas9TsptPj8UsgE3nw4W16hPCQa967ayPYwo5mgNSv22az2rjKNFmFA"
	const cpk = "bn-cpk1mq3ud2vax38ezpyafp5zs9weahmpnh3td3np8hckxsxakqu3aqmslc0sa6"
	_, err = h.EncryptMsg(t.Context(), &pb.EncryptMsgRequest{Pubkey: xpub, Msg: "the message"})
	require.NoError(t, err)
	require.JSONEq(t, `["`+cpk+`","the message"]`, string(*params))
	_, err = h.SignArbitraryMsg(t.Context(), &pb.SignArbitraryMsgRequest{Pubkey: xpub, Msg: "the message"})
	require.NoError(t, err)
	require.JSONEq(t, `["`+cpk+`","the message"]`, string(*params))
	_, err = h.SignArbitraryMsgAsAddr(t.Context(), &pb.SignArbitraryMsgAsAddrRequest{Address: "address", Msg: "the message"})
	require.NoError(t, err)
	require.JSONEq(t, `["address","the message"]`, string(*params))
}

func TestPublicKeyOf(t *testing.T) {
	const cpk = "bn-cpk1mq3ud2vax38ezpyafp5zs9weahmpnh3td3np8hckxsxakqu3aqmslc0sa6"
	got, err := PublicKeyOf("BNsXPub22twW2NG4VmK3BfBcRpA7esTWAxzs86Kccx2ojXmas9TsptPj8UsgE3nw4W16hPCQa967ayPYwo5mgNSv22az2rjKNFmFA")
	require.NoError(t, err)
	require.Equal(t, cpk, got)
	got, err = PublicKeyOf(cpk)
	require.NoError(t, err)
	require.Equal(t, cpk, got)
	_, err = PublicKeyOf("BNsXPub22twW2NG4VmK3BfBcRpA7esTWAxzs86Kccx2ojXmas9TsptPj8UsgE3nw4W16hPCQa967ayPYwo5mgNSv22az2rjKNFmFB")
	require.Error(t, err, "bad checksum")
}
