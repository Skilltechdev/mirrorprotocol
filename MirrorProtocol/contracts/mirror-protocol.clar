;; Mirror Protocol - Synthetic Asset Smart Contract
;; A decentralized platform for creating and trading synthetic assets backed by collateral

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_ASSET_NOT_FOUND (err u404))
(define-constant ERR_INSUFFICIENT_COLLATERAL (err u402))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_POSITION_NOT_FOUND (err u405))
(define-constant ERR_LIQUIDATION_RATIO_BREACH (err u403))
(define-constant ERR_ORACLE_STALE (err u406))
(define-constant MIN_COLLATERAL_RATIO u150) ;; 150%
(define-constant LIQUIDATION_RATIO u130) ;; 130%
(define-constant LIQUIDATION_PENALTY u110) ;; 10% penalty
(define-constant ORACLE_STALENESS_THRESHOLD u144) ;; ~24 hours

;; Data structures
(define-map synthetic-assets
  { asset-id: uint }
  {
    symbol: (string-ascii 10),
    name: (string-ascii 50),
    total-supply: uint,
    oracle-price: uint,
    last-price-update: uint,
    collateral-token: (string-ascii 10),
    min-collateral-ratio: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map collateral-positions
  { asset-id: uint, user: principal }
  {
    collateral-amount: uint,
    synthetic-minted: uint,
    last-interaction: uint,
    collateral-ratio: uint,
    liquidation-price: uint
  }
)

(define-map asset-balances
  { asset-id: uint, user: principal }
  { balance: uint }
)

(define-map oracle-feeds
  { asset-id: uint }
  {
    price-feed-address: principal,
    last-price: uint,
    last-update: uint,
    price-deviation-threshold: uint,
    is-active: bool
  }
)

(define-map liquidation-records
  { position-id: uint }
  {
    liquidator: principal,
    position-owner: principal,
    asset-id: uint,
    collateral-seized: uint,
    debt-cleared: uint,
    penalty-amount: uint,
    liquidated-at: uint
  }
)

(define-map user-stats
  { user: principal }
  {
    total-collateral-value: uint,
    total-synthetic-minted: uint,
    positions-count: uint,
    liquidations-count: uint,
    reputation-score: uint
  }
)

;; Data variables
(define-data-var next-asset-id uint u1)
(define-data-var next-position-id uint u1)
(define-data-var total-assets uint u0)
(define-data-var total-tvl uint u0)
(define-data-var platform-fee-bps uint u50) ;; 0.5% fee

;; Helper functions
(define-private (validate-string-input (input (string-ascii 50)))
  (> (len input) u0)
)

(define-private (validate-asset-id (asset-id uint))
  (and (> asset-id u0) (< asset-id (var-get next-asset-id)))
)

(define-private (calculate-collateral-ratio (collateral-value uint) (debt-value uint))
  (if (> debt-value u0)
    (/ (* collateral-value u100) debt-value)
    u0
  )
)

(define-private (is-oracle-price-fresh (asset-id uint))
  (let ((oracle (map-get? oracle-feeds { asset-id: asset-id })))
    (match oracle
      some-oracle (< (- block-height (get last-update some-oracle)) ORACLE_STALENESS_THRESHOLD)
      false
    )
  )
)

(define-private (calculate-liquidation-price (collateral-amount uint) (synthetic-amount uint) (collateral-price uint))
  (if (> synthetic-amount u0)
    (/ (* synthetic-amount LIQUIDATION_RATIO) (* collateral-amount u100))
    u0
  )
)

(define-private (update-user-stats (user principal) (collateral-change int) (synthetic-change int))
  (let ((stats (default-to 
    { total-collateral-value: u0, total-synthetic-minted: u0, positions-count: u0, 
      liquidations-count: u0, reputation-score: u100 }
    (map-get? user-stats { user: user }))))
    
    (map-set user-stats
      { user: user }
      (merge stats {
        total-collateral-value: (+ (get total-collateral-value stats) (if (> collateral-change 0) (to-uint collateral-change) u0)),
        total-synthetic-minted: (+ (get total-synthetic-minted stats) (if (> synthetic-change 0) (to-uint synthetic-change) u0)),
        reputation-score: (+ (get reputation-score stats) u1)
      })
    )
  )
)

;; Public functions
(define-public (create-synthetic-asset (symbol (string-ascii 10))
                                      (name (string-ascii 50))
                                      (collateral-token (string-ascii 10))
                                      (oracle-address principal)
                                      (initial-price uint))
  (let ((asset-id (var-get next-asset-id)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (validate-string-input symbol) ERR_INVALID_INPUT)
    (asserts! (validate-string-input name) ERR_INVALID_INPUT)
    (asserts! (> initial-price u0) ERR_INVALID_INPUT)
    
    (map-set synthetic-assets
      { asset-id: asset-id }
      {
        symbol: symbol,
        name: name,
        total-supply: u0,
        oracle-price: initial-price,
        last-price-update: block-height,
        collateral-token: collateral-token,
        min-collateral-ratio: MIN_COLLATERAL_RATIO,
        is-active: true,
        created-at: block-height
      }
    )
    
    (map-set oracle-feeds
      { asset-id: asset-id }
      {
        price-feed-address: oracle-address,
        last-price: initial-price,
        last-update: block-height,
        price-deviation-threshold: u500, ;; 5% deviation
        is-active: true
      }
    )
    
    (var-set next-asset-id (+ asset-id u1))
    (var-set total-assets (+ (var-get total-assets) u1))
    (ok asset-id)
  )
)

(define-public (update-oracle-price (asset-id uint) (new-price uint))
  (let (
    (asset (unwrap! (map-get? synthetic-assets { asset-id: asset-id }) ERR_ASSET_NOT_FOUND))
    (oracle (unwrap! (map-get? oracle-feeds { asset-id: asset-id }) ERR_ASSET_NOT_FOUND))
  )
    (asserts! (validate-asset-id asset-id) ERR_ASSET_NOT_FOUND)
    (asserts! (is-eq tx-sender (get price-feed-address oracle)) ERR_UNAUTHORIZED)
    (asserts! (> new-price u0) ERR_INVALID_INPUT)
    
    ;; Update oracle feed
    (map-set oracle-feeds
      { asset-id: asset-id }
      (merge oracle {
        last-price: new-price,
        last-update: block-height
      })
    )
    
    ;; Update asset price
    (map-set synthetic-assets
      { asset-id: asset-id }
      (merge asset {
        oracle-price: new-price,
        last-price-update: block-height
      })
    )
    
    (ok true)
  )
)

(define-public (open-position (asset-id uint) (collateral-amount uint) (synthetic-amount uint))
  (let (
    (asset (unwrap! (map-get? synthetic-assets { asset-id: asset-id }) ERR_ASSET_NOT_FOUND))
    (existing-position (map-get? collateral-positions { asset-id: asset-id, user: tx-sender }))
  )
    (asserts! (validate-asset-id asset-id) ERR_ASSET_NOT_FOUND)
    (asserts! (get is-active asset) ERR_ASSET_NOT_FOUND)
    (asserts! (> collateral-amount u0) ERR_INVALID_INPUT)
    (asserts! (> synthetic-amount u0) ERR_INVALID_INPUT)
    (asserts! (is-oracle-price-fresh asset-id) ERR_ORACLE_STALE)
    
    (let (
      (collateral-value (* collateral-amount u100)) ;; Assuming 1:1 for simplicity
      (debt-value (* synthetic-amount (get oracle-price asset)))
      (collateral-ratio (calculate-collateral-ratio collateral-value debt-value))
    )
      (asserts! (>= collateral-ratio (get min-collateral-ratio asset)) ERR_INSUFFICIENT_COLLATERAL)
      
      (let ((liquidation-price (calculate-liquidation-price collateral-amount synthetic-amount u100)))
        (match existing-position
          some-position
            ;; Add to existing position
            (map-set collateral-positions
              { asset-id: asset-id, user: tx-sender }
              {
                collateral-amount: (+ (get collateral-amount some-position) collateral-amount),
                synthetic-minted: (+ (get synthetic-minted some-position) synthetic-amount),
                last-interaction: block-height,
                collateral-ratio: collateral-ratio,
                liquidation-price: liquidation-price
              }
            )
          ;; Create new position
          (map-set collateral-positions
            { asset-id: asset-id, user: tx-sender }
            {
              collateral-amount: collateral-amount,
              synthetic-minted: synthetic-amount,
              last-interaction: block-height,
              collateral-ratio: collateral-ratio,
              liquidation-price: liquidation-price
            }
          )
        )
        
        ;; Update synthetic asset supply
        (map-set synthetic-assets
          { asset-id: asset-id }
          (merge asset { total-supply: (+ (get total-supply asset) synthetic-amount) })
        )
        
        ;; Update user's synthetic balance
        (let ((current-balance (default-to { balance: u0 } (map-get? asset-balances { asset-id: asset-id, user: tx-sender }))))
          (map-set asset-balances
            { asset-id: asset-id, user: tx-sender }
            { balance: (+ (get balance current-balance) synthetic-amount) }
          )
        )
        
        ;; Update user stats and global TVL
        (update-user-stats tx-sender (to-int collateral-amount) (to-int synthetic-amount))
        (var-set total-tvl (+ (var-get total-tvl) collateral-value))
        
        (ok collateral-ratio)
      )
    )
  )
)

(define-public (close-position (asset-id uint) (synthetic-amount uint))
  (let (
    (asset (unwrap! (map-get? synthetic-assets { asset-id: asset-id }) ERR_ASSET_NOT_FOUND))
    (position (unwrap! (map-get? collateral-positions { asset-id: asset-id, user: tx-sender }) ERR_POSITION_NOT_FOUND))
    (user-balance (unwrap! (map-get? asset-balances { asset-id: asset-id, user: tx-sender }) ERR_POSITION_NOT_FOUND))
  )
    (asserts! (validate-asset-id asset-id) ERR_ASSET_NOT_FOUND)
    (asserts! (> synthetic-amount u0) ERR_INVALID_INPUT)
    (asserts! (<= synthetic-amount (get synthetic-minted position)) ERR_INVALID_INPUT)
    (asserts! (<= synthetic-amount (get balance user-balance)) ERR_INVALID_INPUT)
    
    (let (
      (collateral-to-return (/ (* (get collateral-amount position) synthetic-amount) (get synthetic-minted position)))
      (remaining-synthetic (- (get synthetic-minted position) synthetic-amount))
      (remaining-collateral (- (get collateral-amount position) collateral-to-return))
    )
      
      ;; Update position
      (if (is-eq remaining-synthetic u0)
        ;; Close position entirely
        (map-delete collateral-positions { asset-id: asset-id, user: tx-sender })
        ;; Update partial position
        (map-set collateral-positions
          { asset-id: asset-id, user: tx-sender }
          (merge position {
            collateral-amount: remaining-collateral,
            synthetic-minted: remaining-synthetic,
            last-interaction: block-height
          })
        )
      )
      
      ;; Update user balance
      (map-set asset-balances
        { asset-id: asset-id, user: tx-sender }
        { balance: (- (get balance user-balance) synthetic-amount) }
      )
      
      ;; Update asset supply
      (map-set synthetic-assets
        { asset-id: asset-id }
        (merge asset { total-supply: (- (get total-supply asset) synthetic-amount) })
      )
      
      (ok collateral-to-return)
    )
  )
)

(define-public (liquidate-position (asset-id uint) (position-owner principal))
  (let (
    (asset (unwrap! (map-get? synthetic-assets { asset-id: asset-id }) ERR_ASSET_NOT_FOUND))
    (position (unwrap! (map-get? collateral-positions { asset-id: asset-id, user: position-owner }) ERR_POSITION_NOT_FOUND))
  )
    (asserts! (validate-asset-id asset-id) ERR_ASSET_NOT_FOUND)
    (asserts! (is-oracle-price-fresh asset-id) ERR_ORACLE_STALE)
    
    (let (
      (collateral-value (* (get collateral-amount position) u100))
      (debt-value (* (get synthetic-minted position) (get oracle-price asset)))
      (current-ratio (calculate-collateral-ratio collateral-value debt-value))
    )
      (asserts! (< current-ratio LIQUIDATION_RATIO) ERR_LIQUIDATION_RATIO_BREACH)
      
      (let (
        (penalty-amount (/ (* (get collateral-amount position) LIQUIDATION_PENALTY) u100))
        (liquidator-reward (- (get collateral-amount position) penalty-amount))
        (position-id (var-get next-position-id))
      )
        
        ;; Record liquidation
        (map-set liquidation-records
          { position-id: position-id }
          {
            liquidator: tx-sender,
            position-owner: position-owner,
            asset-id: asset-id,
            collateral-seized: (get collateral-amount position),
            debt-cleared: (get synthetic-minted position),
            penalty-amount: penalty-amount,
            liquidated-at: block-height
          }
        )
        
        ;; Remove position
        (map-delete collateral-positions { asset-id: asset-id, user: position-owner })
        
        ;; Update asset supply
        (map-set synthetic-assets
          { asset-id: asset-id }
          (merge asset { total-supply: (- (get total-supply asset) (get synthetic-minted position)) })
        )
        
        (var-set next-position-id (+ position-id u1))
        (ok liquidator-reward)
      )
    )
  )
)

;; Read-only functions
(define-read-only (get-synthetic-asset (asset-id uint))
  (map-get? synthetic-assets { asset-id: asset-id })
)

(define-read-only (get-position (asset-id uint) (user principal))
  (map-get? collateral-positions { asset-id: asset-id, user: user })
)

(define-read-only (get-asset-balance (asset-id uint) (user principal))
  (map-get? asset-balances { asset-id: asset-id, user: user })
)

(define-read-only (calculate-position-health (asset-id uint) (user principal))
  (let (
    (asset (unwrap! (map-get? synthetic-assets { asset-id: asset-id }) (err u0)))
    (position (unwrap! (map-get? collateral-positions { asset-id: asset-id, user: user }) (err u0)))
  )
    (let (
      (collateral-value (* (get collateral-amount position) u100))
      (debt-value (* (get synthetic-minted position) (get oracle-price asset)))
      (health-ratio (calculate-collateral-ratio collateral-value debt-value))
    )
      (ok {
        collateral-ratio: health-ratio,
        liquidation-threshold: LIQUIDATION_RATIO,
        is-healthy: (>= health-ratio LIQUIDATION_RATIO),
        liquidation-price: (get liquidation-price position)
      })
    )
  )
)

(define-read-only (get-platform-stats)
  (ok {
    total-assets: (var-get total-assets),
    total-tvl: (var-get total-tvl),
    platform-fee-rate: (var-get platform-fee-bps),
    next-asset-id: (var-get next-asset-id)
  })
)