// Package price keeps the USD price of the coin of a network.
package price

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/rs/zerolog"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/config"
)

const (
	fetchTimeout = 5 * time.Second
	maxBodyBytes = 1 << 20

	blockchainInfoURL = "https://blockchain.info/ticker"
	// Orca wECX/USDC pool. wECX is mainnet ECX on Solana.
	wECXURL = "https://api.dexscreener.com/latest/dex/pairs/solana/7T4xAj1ENEuPckhWqz6nJP9ZkvDnFpVF7nLbUAvSwm43"
)

// Fetch downloads a price document.
type Fetch func(ctx context.Context, url string) ([]byte, error)

// DefaultFetch is a plain HTTP GET with a short timeout and a size cap.
func DefaultFetch(ctx context.Context, url string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, fetchTimeout)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, fmt.Errorf("build price request: %w", err)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("fetch price: %w", err)
	}
	defer resp.Body.Close() //nolint:errcheck // read-only body

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("fetch price: unexpected status %s", resp.Status)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxBodyBytes))
	if err != nil {
		return nil, fmt.Errorf("read price body: %w", err)
	}
	return body, nil
}

type source struct {
	symbol   string
	url      string
	parse    func(body []byte) (float64, error)
	interval time.Duration
}

// sourceFor is the price feed of the coin of network: Bitcoin on mainnet, eCash on each other network.
func sourceFor(network config.Network) source {
	if network == config.NetworkMainnet {
		return source{symbol: "BTC", url: blockchainInfoURL, parse: parseBlockchainInfo, interval: 10 * time.Second}
	}
	return source{symbol: "ECX", url: wECXURL, parse: parseDexScreener, interval: time.Minute}
}

func parseBlockchainInfo(body []byte) (float64, error) {
	var doc struct {
		USD *struct {
			Last *float64 `json:"last"`
		} `json:"USD"`
	}
	if err := json.Unmarshal(body, &doc); err != nil {
		return 0, fmt.Errorf("decode blockchain.info: %w", err)
	}
	if doc.USD == nil || doc.USD.Last == nil {
		return 0, errors.New(`blockchain.info: no USD "last" price`)
	}
	return *doc.USD.Last, nil
}

func parseDexScreener(body []byte) (float64, error) {
	var doc struct {
		Pairs []struct {
			PriceUSD string `json:"priceUsd"`
		} `json:"pairs"`
	}
	if err := json.Unmarshal(body, &doc); err != nil {
		return 0, fmt.Errorf("decode dexscreener: %w", err)
	}
	if len(doc.Pairs) == 0 {
		return 0, errors.New(`dexscreener: no "priceUsd" for the pair`)
	}
	price, err := strconv.ParseFloat(doc.Pairs[0].PriceUSD, 64)
	if err != nil {
		return 0, errors.New(`dexscreener: no "priceUsd" for the pair`)
	}
	return price, nil
}

// Quote is the last known price.
type Quote struct {
	// USD is the price of one whole coin, zero before the first good read.
	USD    float64
	Symbol string
	// UpdatedAt is the time of the last good read, zero before it.
	UpdatedAt time.Time
	// Err is the error of the last read, empty when it went well.
	Err string
}

// Feed serves the price of a network's coin. It reads the price in the
// background, at most once per source interval, so no caller waits on a fetch.
type Feed struct {
	src   source
	fetch Fetch
	ctx   context.Context

	mu         sync.Mutex
	quote      Quote
	readAt     time.Time
	refreshing bool
}

// New serves the price of the coin of network. A nil fetch uses DefaultFetch.
func New(ctx context.Context, network config.Network, fetch Fetch) *Feed {
	if fetch == nil {
		fetch = DefaultFetch
	}
	src := sourceFor(network)
	f := &Feed{
		src:   src,
		fetch: fetch,
		ctx:   zerolog.Ctx(ctx).With().Str("price", src.url).Logger().WithContext(context.WithoutCancel(ctx)),
		quote: Quote{Symbol: src.symbol},
	}
	f.startRefresh()
	return f
}

// Quote returns the last known price at once and, past the source interval,
// reads it again in the background for later calls.
func (f *Feed) Quote() Quote {
	f.mu.Lock()
	defer f.mu.Unlock()

	if !f.refreshing && time.Since(f.readAt) >= f.src.interval {
		f.startRefresh()
	}
	return f.quote
}

// startRefresh needs the lock held, or a Feed no one else sees yet.
func (f *Feed) startRefresh() {
	f.refreshing = true
	f.readAt = time.Now()
	go f.refresh()
}

func (f *Feed) refresh() {
	usd, err := f.read()
	f.mu.Lock()
	defer f.mu.Unlock()
	f.refreshing = false
	if err != nil {
		zerolog.Ctx(f.ctx).Debug().Err(err).Msg("refresh price: keep the last price")
		f.quote.Err = err.Error()
		return
	}
	f.quote = Quote{USD: usd, Symbol: f.src.symbol, UpdatedAt: time.Now()}
}

func (f *Feed) read() (float64, error) {
	body, err := f.fetch(f.ctx, f.src.url)
	if err != nil {
		return 0, err
	}
	return f.src.parse(body)
}
