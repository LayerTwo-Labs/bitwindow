package api

import (
	"context"
	"errors"

	"connectrpc.com/connect/v2"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

func nodeModeToProto(m orchestrator.NodeMode) pb.NodeMode {
	switch m {
	case orchestrator.NodeModeFull:
		return pb.NodeMode_NODE_MODE_FULL
	case orchestrator.NodeModeLight:
		return pb.NodeMode_NODE_MODE_LIGHT
	default:
		return pb.NodeMode_NODE_MODE_UNSPECIFIED
	}
}

func nodeModeFromProto(m pb.NodeMode) orchestrator.NodeMode {
	switch m {
	case pb.NodeMode_NODE_MODE_FULL:
		return orchestrator.NodeModeFull
	case pb.NodeMode_NODE_MODE_LIGHT:
		return orchestrator.NodeModeLight
	default:
		return orchestrator.NodeModeUnset
	}
}

// currentNetwork reports the network the orchestrator serves.
func (h *WalletHandler) currentNetwork() config.Network {
	if h.orch == nil {
		return ""
	}
	return config.Network(h.orch.CurrentNetwork())
}

// GetNodeMode reports the mode the user picked. UNSPECIFIED means they never
// picked, so the frontend must ask before it boots anything.
func (h *WalletHandler) GetNodeMode(
	ctx context.Context, req *pb.GetNodeModeRequest,
) (*pb.GetNodeModeResponse, error) {
	if h.orch == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "orchestrator not wired")
	}
	network := h.currentNetwork()
	mode := orchestrator.NodeModeForNetwork(orchestrator.ReadNodeMode(h.orch.BitwindowDir, network), network)
	return &pb.GetNodeModeResponse{
		Mode:                    nodeModeToProto(mode),
		LightModeAvailable:      config.SupportsLightMode(network),
		RemoteEnforcerAvailable: h.orch.RemoteEnforcerURL(network) != "",
		RemoteEnforcerNetworks:  h.orch.RemoteEnforcerNetworks(),
	}, nil
}

// SetNodeMode changes the mode and restarts active sidechains.
func (h *WalletHandler) SetNodeMode(
	ctx context.Context, req *pb.SetNodeModeRequest,
) (*pb.SetNodeModeResponse, error) {
	if h.orch == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "orchestrator not wired")
	}
	mode := nodeModeFromProto(req.Mode)
	if mode == orchestrator.NodeModeUnset {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "pick full or light")
	}
	network := h.currentNetwork()
	if mode == orchestrator.NodeModeLight && !config.SupportsLightMode(network) {
		return nil, connect.Errorf(connect.CodeFailedPrecondition,
			"%s has no remote enforcer or Bitcoin wallet server", network)
	}
	if err := h.orch.SetNodeMode(ctx, mode); err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	return &pb.SetNodeModeResponse{}, nil
}

// GetRemoteEnforcer reports the remote enforcer endpoint of the current network.
func (h *WalletHandler) GetRemoteEnforcer(
	ctx context.Context, req *pb.GetRemoteEnforcerRequest,
) (*pb.GetRemoteEnforcerResponse, error) {
	if h.orch == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "orchestrator not wired")
	}
	network := h.currentNetwork()
	return &pb.GetRemoteEnforcerResponse{
		Url:        h.orch.RemoteEnforcerURL(network),
		IsOverride: h.orch.RemoteEnforcerOverride(network) != "",
		DefaultUrl: config.RemoteEnforcerURLForNetwork(network),
	}, nil
}

// SetRemoteEnforcer stores the user remote enforcer endpoint of the current
// network. An empty URL clears it.
func (h *WalletHandler) SetRemoteEnforcer(
	ctx context.Context, req *pb.SetRemoteEnforcerRequest,
) (*pb.SetRemoteEnforcerResponse, error) {
	if h.orch == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "orchestrator not wired")
	}
	if err := h.orch.SetRemoteEnforcerOverride(req.Url); err != nil {
		if errors.Is(err, config.ErrInvalidRemoteEnforcerURL) {
			return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
		}
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	return &pb.SetRemoteEnforcerResponse{Url: h.orch.RemoteEnforcerURL(h.currentNetwork())}, nil
}
