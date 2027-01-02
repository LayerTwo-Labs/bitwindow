package api

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"connectrpc.com/connect/v2"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
)

var _ rpc.BitcoinConfServiceHandler = new(BitcoinConfHandler)

// BitcoinConfHandler implements the BitcoinConfService gRPC handler.
type BitcoinConfHandler struct {
	orch *orchestrator.Orchestrator
	conf *config.BitcoinConfManager
}

func NewBitcoinConfHandler(orch *orchestrator.Orchestrator) *BitcoinConfHandler {
	return &BitcoinConfHandler{orch: orch, conf: orch.BitcoinConf}
}

func (h *BitcoinConfHandler) GetBitcoinConfig(ctx context.Context, req *pb.GetBitcoinConfigRequest) (*pb.GetBitcoinConfigResponse, error) {
	if h.conf == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "bitcoin config manager not initialized")
	}

	// Reload from disk to get latest state
	if err := h.conf.LoadConfig(false); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("reload config: %w", err).Error())
	}

	network := h.conf.Network
	networkSupportsSidechains := network == config.NetworkECash ||
		network == config.NetworkSignet ||
		network == config.NetworkRegtest

	// Resolved, not raw: consumers use these to authenticate to Core, so on a
	// cookie-authenticated install the raw settings are empty and they must
	// get the cookie pair instead. Empty when Core is not up yet.
	rpcUser, rpcPassword, err := h.conf.GetRPCCredentials()
	if err != nil {
		rpcUser, rpcPassword = "", ""
	}

	var configContent string
	if h.conf.Config != nil {
		configContent = h.conf.Config.Serialize()
	}
	defaultDatadir, ecashDatadir := h.groupDatadirs()

	return &pb.GetBitcoinConfigResponse{
		Network:                   string(network),
		RpcPort:                   int32(h.conf.GetRPCPort()),
		HasPrivateConf:            h.conf.HasPrivateConf,
		ConfigPath:                h.conf.ConfigPath,
		DetectedDataDir:           h.conf.DetectedDataDir,
		ConfigContent:             configContent,
		NetworkSupportsSidechains: networkSupportsSidechains,
		IsDemoMode:                network == config.NetworkMainnet,
		RpcUser:                   rpcUser,
		RpcPassword:               rpcPassword,
		DefaultDatadir:            defaultDatadir,
		EcashDatadir:              ecashDatadir,
		EcashEsploraUrl:           config.EsploraURLForNetwork(config.NetworkECash),
		EcashExplorerHost:         config.ECashExplorerHost(),
		EsploraUrl:                config.EsploraURLForNetwork(network),
		MustSelectDatadir:         h.orch.PlanNetworkChange(orchestrator.NetworkChangeRequest{}).MustSelectDatadir,
	}, nil
}

// groupDatadirs returns the datadir slot of each group.
func (h *BitcoinConfHandler) groupDatadirs() (defaultDatadir, ecashDatadir string) {
	if h.conf.Config == nil {
		return "", ""
	}
	defaultDatadir = h.conf.Config.GetGroupDatadir(config.DatadirGroupDefault)
	ecashDatadir = h.conf.Config.GetGroupDatadir(config.DatadirGroupECash)
	// If the active group has a live datadir but no slot recorded yet
	// (fresh install or hand-edited conf), surface the live value as
	// the active slot so the UI doesn't claim "no datadir set".
	activeGroup := config.DatadirGroupForNetwork(h.conf.Network)
	if liveDatadir := h.conf.Config.GetSetting("datadir"); liveDatadir != "" {
		if activeGroup == config.DatadirGroupDefault && defaultDatadir == "" {
			defaultDatadir = liveDatadir
		}
		if activeGroup == config.DatadirGroupECash && ecashDatadir == "" {
			ecashDatadir = liveDatadir
		}
	}
	return defaultDatadir, ecashDatadir
}

func (h *BitcoinConfHandler) GetBitcoinDataDir(ctx context.Context, req *pb.GetBitcoinDataDirRequest) (*pb.GetBitcoinDataDirResponse, error) {
	if h.conf == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "bitcoin config manager not initialized")
	}
	if err := h.conf.LoadConfig(false); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("reload config: %w", err).Error())
	}
	defaultDatadir, ecashDatadir := h.groupDatadirs()
	group := config.DatadirGroupForNetwork(h.conf.Network)
	dataDir, pickedDir := defaultDatadir, defaultDatadir
	if group == config.DatadirGroupECash {
		dataDir, pickedDir = ecashDatadir, ecashDatadir
		if filepath.Base(ecashDatadir) == string(group) {
			pickedDir = filepath.Dir(ecashDatadir)
		}
	}
	return &pb.GetBitcoinDataDirResponse{
		Network:        string(h.conf.Network),
		DataDir:        dataDir,
		HasPrivateConf: h.conf.HasPrivateConf,
		PickedDir:      pickedDir,
	}, nil
}

func (h *BitcoinConfHandler) GetBitcoinNetworkInfo(ctx context.Context, req *pb.GetBitcoinNetworkInfoRequest) (*pb.GetBitcoinNetworkInfoResponse, error) {
	if h.conf == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "bitcoin config manager not initialized")
	}
	return bitcoinNetworkInfo(h.conf.Network, h.conf.HasPrivateConf, h.conf.Config), nil
}

// bitcoinNetworkInfo copies only the named non-secret keys, so a new secret key in the conf never reaches a web session.
func bitcoinNetworkInfo(network config.Network, hasPrivateConf bool, conf *config.BitcoinConfig) *pb.GetBitcoinNetworkInfoResponse {
	res := &pb.GetBitcoinNetworkInfoResponse{Network: string(network), HasPrivateConf: hasPrivateConf}
	if conf == nil {
		return res
	}
	section := config.CoreSectionForNetwork(network)
	if network == config.NetworkSignet {
		res.SignetChallenge = conf.GetEffectiveSetting("signetchallenge", section)
	}
	res.Addnodes = conf.GetEffectiveValues("addnode", section)
	res.ConnectPeers = conf.GetEffectiveValues("connect", section)
	return res
}

func (h *BitcoinConfHandler) PrepareNetworkChange(ctx context.Context, req *pb.PrepareNetworkChangeRequest) (*pb.NetworkChangePlan, error) {
	network := strings.TrimSpace(req.Network)
	if _, known := h.orch.NetworkForOption(network); !known {
		if _, named := config.LookupNetwork(network); network != "" && !named {
			return nil, connect.Errorf(connect.CodeInvalidArgument, "unknown network %q", network)
		}
	}
	plan := h.orch.PlanNetworkChange(orchestrator.NetworkChangeRequest{
		Network:       network,
		WalletBackend: walletBackendFromProto(req.WalletBackend),
		WalletID:      strings.TrimSpace(req.WalletId),
	})
	return networkChangePlanToProto(plan), nil
}

func (h *BitcoinConfHandler) ListNetworks(ctx context.Context, req *pb.ListNetworksRequest) (*pb.ListNetworksResponse, error) {
	return &pb.ListNetworksResponse{Networks: networkOptionsToProto(h.orch.ListNetworks())}, nil
}

func networkOptionsToProto(options []orchestrator.NetworkOption) []*pb.NetworkOption {
	rows := make([]*pb.NetworkOption, 0, len(options))
	for _, o := range options {
		rows = append(rows, &pb.NetworkOption{
			Id:            o.ID,
			DisplayName:   o.DisplayName,
			Network:       string(o.Network),
			IsCurrent:     o.IsCurrent,
			ExplorerHost:  o.ExplorerHost,
			SolanaSiteUrl: o.SolanaSiteURL,
		})
	}
	return rows
}

func (h *BitcoinConfHandler) TakeNewNetworks(ctx context.Context, req *pb.TakeNewNetworksRequest) (*pb.TakeNewNetworksResponse, error) {
	return &pb.TakeNewNetworksResponse{Networks: networkOptionsToProto(h.orch.TakeNewNetworks())}, nil
}

func (h *BitcoinConfHandler) SetBitcoinConfigNetwork(ctx context.Context, req *pb.SetBitcoinConfigNetworkRequest) (*pb.SetBitcoinConfigNetworkResponse, error) {
	if h.conf == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "bitcoin config manager not initialized")
	}

	selection := strings.TrimSpace(req.Network)
	if selection == "" {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "network is required")
	}

	network, ok := h.orch.NetworkForOption(selection)
	if !ok {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "unknown network %q", selection)
	}
	networkStr := string(network)

	dataDir, err := config.CleanDataDir(req.DataDir)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	if dataDir != "" {
		if err := validateDirWritable(dataDir); err != nil {
			return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("directory not writable: %w", err).Error())
		}
		if err := h.conf.UpdateDataDir(dataDir, network); err != nil {
			return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("update datadir: %w", err).Error())
		}
	}

	if _, known := config.LookupNetwork(networkStr); networkStr != "" && !known {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "unknown network %q", networkStr)
	}
	// Apply is authoritative: re-plan so a stale prepare can't smuggle through a
	// requirement the user never resolved.
	plan := h.orch.PlanNetworkChange(orchestrator.NetworkChangeRequest{Network: networkStr})
	if plan.MustSelectDatadir {
		return nil, requirementsUnmet(plan)
	}

	if err := h.orch.SwapNetwork(ctx, network); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("swap network: %w", err).Error())
	}

	return &pb.SetBitcoinConfigNetworkResponse{Applied: networkChangePlanToProto(plan)}, nil
}

func (h *BitcoinConfHandler) WriteBitcoinConfig(ctx context.Context, req *pb.WriteBitcoinConfigRequest) (*pb.WriteBitcoinConfigResponse, error) {
	if h.conf == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "bitcoin config manager not initialized")
	}

	if err := h.conf.WriteConfig(req.ConfigContent); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("write config: %w", err).Error()).WithCause(err)
	}
	if err := h.conf.LoadConfig(false); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("reload config: %w", err).Error()).WithCause(err)
	}

	return &pb.WriteBitcoinConfigResponse{}, nil
}

func (h *BitcoinConfHandler) SetBitcoinConfigDataDir(ctx context.Context, req *pb.SetBitcoinConfigDataDirRequest) (*pb.SetBitcoinConfigDataDirResponse, error) {
	if h.conf == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "bitcoin config manager not initialized")
	}

	networkStr := strings.TrimSpace(req.Network)
	if networkStr == "" {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "network is required")
	}
	forNetwork, known := config.LookupNetwork(networkStr)
	if !known {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "unknown network %q", networkStr)
	}

	dataDir, err := config.CleanDataDir(req.DataDir)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	// Validate writability when setting (not clearing) a datadir.
	if dataDir != "" {
		if err := validateDirWritable(dataDir); err != nil {
			return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("directory not writable: %w", err).Error())
		}
	}

	if err := h.conf.UpdateDataDir(dataDir, forNetwork); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("update datadir: %w", err).Error())
	}

	return &pb.SetBitcoinConfigDataDirResponse{}, nil
}

// validateDirWritable creates and removes a probe file to confirm the
// directory exists and is writable by the current process.
func validateDirWritable(dir string) error {
	probe := filepath.Join(dir, ".bitwindow_test")
	if err := os.WriteFile(probe, []byte("test"), 0o644); err != nil {
		return err
	}
	return os.Remove(probe)
}
