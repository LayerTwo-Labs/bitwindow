package truthcoin

import (
	"context"
	"encoding/json"
	"os"
	"strconv"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/truthcoin/v1"
)

func TestChannelAndBallotHandlersCallNodeMethods(t *testing.T) {
	raw, err := os.ReadFile("testdata/openapi_schema.json")
	require.NoError(t, err)
	var schema struct {
		Paths map[string]json.RawMessage `json:"paths"`
	}
	require.NoError(t, json.Unmarshal(raw, &schema))

	voter := "tNvoter"
	feeRate := int64(1)
	state := `{"channel_id":"c1","number":3,"type":"Update","balances":[{"sats":5,"shares":[1,0]},{"sats":5,"shares":[0,1]}]}`
	signed := `{"state":` + state + `,"authorization":{"verifying_key":"vk","signature":"sig"}}`

	cases := []struct {
		name       string
		result     string
		call       func(context.Context, *Handler) (string, error)
		wantMethod string
		wantParams string
		wantResult string
	}{
		{
			name:   "VoteSubmit as a voter",
			result: `"votetx"`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.VoteSubmit(ctx, &pb.VoteSubmitRequest{VotesJson: `[{"decision_id":"d1","vote_value":1}]`, Voter: &voter})
				if err != nil {
					return "", err
				}
				return resp.Txid, nil
			},
			wantMethod: "vote_submit",
			wantParams: `[[{"decision_id":"d1","vote_value":1}],null,"tNvoter"]`,
			wantResult: `votetx`,
		},
		{
			name:   "VoteReveal",
			result: `"revealtx"`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.VoteReveal(ctx, &pb.VoteRevealRequest{VotingPeriod: 4, Voter: &voter})
				if err != nil {
					return "", err
				}
				return resp.Txid, nil
			},
			wantMethod: "vote_reveal",
			wantParams: `[4,null,"tNvoter"]`,
			wantResult: `revealtx`,
		},
		{
			name:   "ListOpenPeriods",
			result: `[{"period_index":5,"cheapest_available_slot_sats":1000,"cheapest_available_tier":0,"slots_available_by_tier":[3,0,0,0,0]}]`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ListOpenPeriods(ctx, &pb.ListOpenPeriodsRequest{})
				if err != nil {
					return "", err
				}
				return resp.PeriodsJson, nil
			},
			wantMethod: "list_open_periods_with_pricing",
			wantResult: `[{"period_index":5,"cheapest_available_slot_sats":1000,"cheapest_available_tier":0,"slots_available_by_tier":[3,0,0,0,0]}]`,
		},
		{
			name:   "ImportPrivateKey",
			result: `"tNimported"`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ImportPrivateKey(ctx, &pb.ImportPrivateKeyRequest{PrivateKey: "ab"})
				if err != nil {
					return "", err
				}
				return resp.Address, nil
			},
			wantMethod: "import_private_key",
			wantParams: `["ab"]`,
			wantResult: `tNimported`,
		},
		{
			name:   "ChannelListMine",
			result: `{"channels":[],"pending_opens":[]}`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelListMine(ctx, &pb.ChannelListMineRequest{})
				if err != nil {
					return "", err
				}
				return resp.ResultJson, nil
			},
			wantMethod: "channel_list_mine",
			wantResult: `{"channels":[],"pending_opens":[]}`,
		},
		{
			name:   "ChannelOpen",
			result: `{"channel_id":"c1","transaction":{},"txid":null}`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelOpen(ctx, &pb.ChannelOpenRequest{
					MarketId:    "m1",
					Parties:     []string{"tNa", "tNb"},
					OpeningJson: `[{"sats":10,"shares":[0,0]},{"sats":0,"shares":[5,0]}]`,
					Window:      144,
					FeeRate:     &feeRate,
				})
				if err != nil {
					return "", err
				}
				return resp.ResultJson, nil
			},
			wantMethod: "channel_open",
			wantParams: `[{"market_id":"m1","parties":["tNa","tNb"],"opening":[{"sats":10,"shares":[0,0]},{"sats":0,"shares":[5,0]}],"window":144,"fee_rate":1}]`,
			wantResult: `{"channel_id":"c1","transaction":{},"txid":null}`,
		},
		{
			name:   "ChannelSignActor",
			result: `{"verifying_key":"vk","signature":"sig"}`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelSignActor(ctx, &pb.ChannelSignActorRequest{TransactionJson: `{"inputs":[]}`, Party: "tNb", BalanceJson: `{"sats":0,"shares":[5,0]}`})
				if err != nil {
					return "", err
				}
				return resp.ProofJson, nil
			},
			wantMethod: "channel_sign_actor",
			wantParams: `[{"inputs":[]},"tNb",{"sats":0,"shares":[5,0]}]`,
			wantResult: `{"verifying_key":"vk","signature":"sig"}`,
		},
		{
			name:   "ChannelSendOpen",
			result: `"opentx"`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelSendOpen(ctx, &pb.ChannelSendOpenRequest{ChannelId: "c1", ProofJson: `{"verifying_key":"vk","signature":"sig"}`})
				if err != nil {
					return "", err
				}
				return resp.Txid, nil
			},
			wantMethod: "channel_send_open",
			wantParams: `["c1",{"verifying_key":"vk","signature":"sig"}]`,
			wantResult: `opentx`,
		},
		{
			name:   "ChannelForget",
			result: `null`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				_, err := h.ChannelForget(ctx, &pb.ChannelForgetRequest{ChannelId: "c1"})
				return "", err
			},
			wantMethod: "channel_forget",
			wantParams: `["c1"]`,
		},
		{
			name:   "ChannelExport",
			result: `[]`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelExport(ctx, &pb.ChannelExportRequest{})
				if err != nil {
					return "", err
				}
				return resp.RecordsJson, nil
			},
			wantMethod: "channel_export",
			wantResult: `[]`,
		},
		{
			name:   "ChannelImport",
			result: `2`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelImport(ctx, &pb.ChannelImportRequest{RecordsJson: `[{"channel_id":"c1"},{"channel_id":"c2"}]`})
				if err != nil {
					return "", err
				}
				return strconv.FormatInt(resp.Imported, 10), nil
			},
			wantMethod: "channel_import",
			wantParams: `[[{"channel_id":"c1"},{"channel_id":"c2"}]]`,
			wantResult: `2`,
		},
		{
			name:   "ChannelPropose",
			result: `{"update":` + state + `,"lock_in":` + state + `}`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelPropose(ctx, &pb.ChannelProposeRequest{ChannelId: "c1", Party: "tNa", TradeJson: `{"outcome_index":1,"shares":10,"sats":6,"fee_payer":"tNa"}`})
				if err != nil {
					return "", err
				}
				return resp.ResultJson, nil
			},
			wantMethod: "channel_propose",
			wantParams: `["c1","tNa",{"outcome_index":1,"shares":10,"sats":6,"fee_payer":"tNa"}]`,
			wantResult: `{"update":` + state + `,"lock_in":` + state + `}`,
		},
		{
			name:   "ChannelSign",
			result: signed,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelSign(ctx, &pb.ChannelSignRequest{StateJson: state, Signer: "tNa"})
				if err != nil {
					return "", err
				}
				return resp.SignedJson, nil
			},
			wantMethod: "channel_sign",
			wantParams: `[` + state + `,"tNa"]`,
			wantResult: signed,
		},
		{
			name:   "ChannelStore",
			result: `false`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelStore(ctx, &pb.ChannelStoreRequest{SignedStateJson: signed})
				if err != nil {
					return "", err
				}
				if resp.Guilty {
					return "guilty", nil
				}
				return "kept", nil
			},
			wantMethod: "channel_store",
			wantParams: `[` + signed + `]`,
			wantResult: `kept`,
		},
		{
			name:   "ChannelClose with a state",
			result: `"closetx"`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelClose(ctx, &pb.ChannelCloseRequest{ChannelId: "c1", Closer: "tNa", StateJson: &signed})
				if err != nil {
					return "", err
				}
				return resp.Txid, nil
			},
			wantMethod: "channel_close",
			wantParams: `[{"channel_id":"c1","closer":"tNa","state":` + signed + `,"accept":false,"fee_rate":null}]`,
			wantResult: `closetx`,
		},
		{
			name:   "ChannelClose that accepts a post",
			result: `"paytx"`,
			call: func(ctx context.Context, h *Handler) (string, error) {
				resp, err := h.ChannelClose(ctx, &pb.ChannelCloseRequest{ChannelId: "c1", Closer: "tNa", Accept: true})
				if err != nil {
					return "", err
				}
				return resp.Txid, nil
			},
			wantMethod: "channel_close",
			wantParams: `[{"channel_id":"c1","closer":"tNa","state":null,"accept":true,"fee_rate":null}]`,
			wantResult: `paytx`,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			var method, params string
			h := votingStubNode(t, tc.result, &method, &params)

			got, err := tc.call(context.Background(), h)
			require.NoError(t, err)

			assert.Equal(t, tc.wantMethod, method)
			assert.Contains(t, schema.Paths, method)
			if tc.wantParams == "" {
				assert.Empty(t, params)
			} else {
				assert.JSONEq(t, tc.wantParams, params)
			}
			assert.Equal(t, tc.wantResult, got)
		})
	}
}

func TestChannelHandlersRefuseBadJSON(t *testing.T) {
	var method, params string
	h := votingStubNode(t, `null`, &method, &params)
	_, err := h.ChannelSign(context.Background(), &pb.ChannelSignRequest{StateJson: `{`, Signer: "tNa"})
	require.Error(t, err)
	assert.Empty(t, method)
}
