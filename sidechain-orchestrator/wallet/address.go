package wallet

import (
	"fmt"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
)

// DecodeAddress decodes an address of net. It refuses an address of another
// network, which btcutil.DecodeAddress accepts.
func DecodeAddress(address string, net *chaincfg.Params) (btcutil.Address, error) {
	addr, err := btcutil.DecodeAddress(address, net)
	if err != nil {
		return nil, err
	}
	if !addr.IsForNet(net) {
		return nil, fmt.Errorf("address %s is not a %s address", address, net.Name)
	}
	return addr, nil
}
