package wallet

import "connectrpc.com/connect/v2"

// receiveGapLimit is how many unused receive addresses in a row a wallet hands
// out. A restore stops its walk after that many, so it finds each of them.
const receiveGapLimit = electrumGapLimit

// checkReceiveGap refuses a receive index that a restore of the seed misses.
// highestUsed is -1 when no address received funds.
func checkReceiveGap(index, highestUsed int32) error {
	if index-highestUsed <= receiveGapLimit {
		return nil
	}
	return connect.Errorf(
		connect.CodeFailedPrecondition,
		"the last %d addresses are unused, use one of them first", receiveGapLimit,
	)
}
