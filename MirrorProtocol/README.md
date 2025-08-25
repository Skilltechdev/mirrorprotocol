# Mirror Protocol

A decentralized synthetic asset platform built with Clarity smart contracts that enables users to mint and trade synthetic versions of real-world assets using cryptocurrency collateral.

## Overview

Mirror Protocol allows users to gain exposure to traditional financial markets (stocks, commodities, forex) without owning the underlying assets. Users deposit collateral to mint synthetic assets that track real-world prices via oracle feeds.

## Quick Start

### Create Synthetic Asset (Owner Only)
```clarity
(contract-call? .mirror-protocol create-synthetic-asset
  "sAAPL" "Synthetic Apple Stock" "BTC" oracle-address u15000)
```

### Open Position & Mint Synthetics
```clarity
;; Deposit 1000 units collateral, mint 100 synthetic tokens
(contract-call? .mirror-protocol open-position u1 u1000 u100)
```

### Close Position & Burn Synthetics
```clarity
;; Burn 50 synthetic tokens to reclaim collateral
(contract-call? .mirror-protocol close-position u1 u50)
```

## Core Features

- **Collateral-Backed Synthetics**: 150% minimum collateral ratio
- **Oracle Price Feeds**: Real-time price updates from trusted sources  
- **Liquidation System**: Automated liquidation at 130% collateral ratio
- **Multi-Asset Support**: Stocks, commodities, forex synthetics
- **Position Health Monitoring**: Real-time risk assessment

## Risk Parameters

- **Min Collateral Ratio**: 150%
- **Liquidation Threshold**: 130% 
- **Liquidation Penalty**: 10%
- **Oracle Staleness**: 24 hours max

## Use Cases

- **Synthetic Stocks**: Trade $sAAPL, $sTSLA without owning shares
- **Commodity exposure**: Access $sGOLD, $sOIL markets
- **Forex trading**: Trade synthetic currencies $sEUR, $sJPY
- **Portfolio hedging**: Hedge crypto positions with traditional assets

## Security

- Overcollateralized positions ensure protocol solvency
- Oracle validation prevents stale price manipulation
- Automated liquidations maintain system health
- Input validation on all user interactions