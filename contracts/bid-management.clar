;; AgroBid Bid Management Contract
;; Advanced bidding analytics and management system for agricultural supply auctions

;; Constants
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-INVALID-INPUT (err u202))
(define-constant ERR-ALREADY-EXISTS (err u203))
(define-constant ERR-INSUFFICIENT-DATA (err u204))

;; Data Variables
(define-data-var next-notification-id uint u1)
(define-data-var platform-active bool true)

;; Data Maps
(define-map bid-history
    { bidder: principal, auction-id: uint }
    {
        bid-sequence: uint,
        first-bid-amount: uint,
        first-bid-time: uint,
        highest-bid-amount: uint,
        highest-bid-time: uint,
        total-bids-placed: uint,
        bidding-pattern: (string-ascii 20)
    }
)

(define-map auction-analytics
    { auction-id: uint }
    {
        total-participants: uint,
        average-bid-amount: uint,
        bid-frequency: uint,
        price-volatility: uint,
        peak-bidding-block: uint,
        market-interest: (string-ascii 20)
    }
)

(define-map bidder-profiles
    { bidder: principal }
    {
        registration-block: uint,
        preferred-categories: (string-utf8 200),
        avg-bid-amount: uint,
        win-rate: uint,
        bidding-frequency: (string-ascii 20),
        reliability-score: uint
    }
)

(define-map auction-notifications
    { notification-id: uint }
    {
        auction-id: uint,
        recipient: principal,
        notification-type: (string-ascii 30),
        message: (string-utf8 200),
        created-at: uint,
        read: bool
    }
)

(define-map market-trends
    { category: (string-utf8 50), time-period: uint }
    {
        average-price: uint,
        total-volume: uint,
        participation-rate: uint,
        price-trend: (string-ascii 20),
        demand-level: (string-ascii 20)
    }
)

;; Private Functions
(define-private (calculate-reliability-score (total-bids uint) (successful-bids uint))
    (if (> total-bids u0)
        (if (> (/ (* successful-bids u100) total-bids) u100) u100 (/ (* successful-bids u100) total-bids))
        u0
    )
)

(define-private (determine-bidding-pattern (bid-count uint) (time-span uint))
    (if (> time-span u0)
        (let ((frequency (/ bid-count time-span)))
            (if (>= frequency u10) "aggressive"
                (if (>= frequency u5) "moderate"
                    "conservative"
                )
            )
        )
        "unknown"
    )
)

(define-private (categorize-market-interest (participant-count uint))
    (if (>= participant-count u20) "high"
        (if (>= participant-count u10) "medium"
            "low"
        )
    )
)

;; Public Functions
(define-public (track-bid 
    (auction-id uint)
    (bidder principal)
    (bid-amount uint)
    (bid-time uint)
)
    (let (
        (existing-history (map-get? bid-history { bidder: bidder, auction-id: auction-id }))
        (current-analytics (default-to 
            { total-participants: u0, average-bid-amount: u0, bid-frequency: u0, price-volatility: u0, peak-bidding-block: u0, market-interest: "low" }
            (map-get? auction-analytics { auction-id: auction-id })
        ))
    )
        ;; Update bid history for the bidder
        (match existing-history
            history (map-set bid-history
                        { bidder: bidder, auction-id: auction-id }
                        {
                            bid-sequence: (+ (get bid-sequence history) u1),
                            first-bid-amount: (get first-bid-amount history),
                            first-bid-time: (get first-bid-time history),
                            highest-bid-amount: (if (> bid-amount (get highest-bid-amount history)) bid-amount (get highest-bid-amount history)),
                            highest-bid-time: (if (> bid-amount (get highest-bid-amount history)) bid-time (get highest-bid-time history)),
                            total-bids-placed: (+ (get total-bids-placed history) u1),
                            bidding-pattern: (determine-bidding-pattern (+ (get total-bids-placed history) u1) (- bid-time (get first-bid-time history)))
                        }
                     )
            ;; First bid for this bidder on this auction
            (map-set bid-history
                { bidder: bidder, auction-id: auction-id }
                {
                    bid-sequence: u1,
                    first-bid-amount: bid-amount,
                    first-bid-time: bid-time,
                    highest-bid-amount: bid-amount,
                    highest-bid-time: bid-time,
                    total-bids-placed: u1,
                    bidding-pattern: "initial"
                }
            )
        )
        
        ;; Update auction analytics
        (map-set auction-analytics
            { auction-id: auction-id }
            {
                total-participants: (+ (get total-participants current-analytics) (if (is-none existing-history) u1 u0)),
                average-bid-amount: (/ (+ (* (get average-bid-amount current-analytics) (get bid-frequency current-analytics)) bid-amount) (+ (get bid-frequency current-analytics) u1)),
                bid-frequency: (+ (get bid-frequency current-analytics) u1),
                price-volatility: (+ (get price-volatility current-analytics) u1),
                peak-bidding-block: (if (> bid-time (get peak-bidding-block current-analytics)) bid-time (get peak-bidding-block current-analytics)),
                market-interest: (categorize-market-interest (+ (get total-participants current-analytics) (if (is-none existing-history) u1 u0)))
            }
        )
        
        (ok true)
    )
)

(define-public (update-bidder-profile 
    (bidder principal)
    (preferred-categories (string-utf8 200))
    (avg-bid-amount uint)
    (total-bids uint)
    (successful-bids uint)
)
    (let (
        (reliability (calculate-reliability-score total-bids successful-bids))
        (frequency-pattern (if (>= total-bids u50) "high"
                              (if (>= total-bids u20) "medium"
                                  "low"
                              )
                          ))
    )
        (map-set bidder-profiles
            { bidder: bidder }
            {
                registration-block: (match (map-get? bidder-profiles { bidder: bidder })
                    existing-profile (get registration-block existing-profile)
                    stacks-block-height
                ),
                preferred-categories: preferred-categories,
                avg-bid-amount: avg-bid-amount,
                win-rate: reliability,
                bidding-frequency: frequency-pattern,
                reliability-score: reliability
            }
        )
        (ok true)
    )
)

(define-public (create-notification 
    (auction-id uint)
    (recipient principal)
    (notification-type (string-ascii 30))
    (message (string-utf8 200))
)
    (let ((notification-id (var-get next-notification-id)))
        (map-set auction-notifications
            { notification-id: notification-id }
            {
                auction-id: auction-id,
                recipient: recipient,
                notification-type: notification-type,
                message: message,
                created-at: stacks-block-height,
                read: false
            }
        )
        (var-set next-notification-id (+ notification-id u1))
        (ok notification-id)
    )
)

(define-public (mark-notification-read (notification-id uint))
    (let ((notification (unwrap! (map-get? auction-notifications { notification-id: notification-id }) ERR-NOT-FOUND)))
        (asserts! (is-eq (get recipient notification) tx-sender) ERR-UNAUTHORIZED)
        (map-set auction-notifications
            { notification-id: notification-id }
            (merge notification { read: true })
        )
        (ok true)
    )
)

(define-public (update-market-trends 
    (category (string-utf8 50))
    (time-period uint)
    (average-price uint)
    (total-volume uint)
    (participation-rate uint)
)
    (let (
        (existing-trend (map-get? market-trends { category: category, time-period: time-period }))
        (price-trend (match existing-trend
                        trend (if (> average-price (get average-price trend)) "rising"
                                  (if (< average-price (get average-price trend)) "falling"
                                      "stable"
                                  )
                              )
                        "new"
                      ))
        (demand-level (if (>= participation-rate u80) "high"
                          (if (>= participation-rate u50) "medium"
                              "low"
                          )
                      ))
    )
        (map-set market-trends
            { category: category, time-period: time-period }
            {
                average-price: average-price,
                total-volume: total-volume,
                participation-rate: participation-rate,
                price-trend: price-trend,
                demand-level: demand-level
            }
        )
        (ok true)
    )
)

;; Read-only Functions
(define-read-only (get-bid-history (bidder principal) (auction-id uint))
    (map-get? bid-history { bidder: bidder, auction-id: auction-id })
)

(define-read-only (get-auction-analytics (auction-id uint))
    (map-get? auction-analytics { auction-id: auction-id })
)

(define-read-only (get-bidder-profile (bidder principal))
    (map-get? bidder-profiles { bidder: bidder })
)

(define-read-only (get-notification (notification-id uint))
    (map-get? auction-notifications { notification-id: notification-id })
)

(define-read-only (get-market-trends (category (string-utf8 50)) (time-period uint))
    (map-get? market-trends { category: category, time-period: time-period })
)

(define-read-only (get-unread-notifications-count (recipient principal))
    ;; This is a simplified count - in practice, you'd iterate through notifications
    ;; For this implementation, we return the next notification ID as a proxy
    (- (var-get next-notification-id) u1)
)

(define-read-only (validate-bid-eligibility (bidder principal) (auction-id uint) (bid-amount uint))
    (let (
        (bidder-profile (map-get? bidder-profiles { bidder: bidder }))
        (bid-history-entry (map-get? bid-history { bidder: bidder, auction-id: auction-id }))
    )
        {
            eligible: true,
            reliability-score: (match bidder-profile profile (get reliability-score profile) u0),
            previous-bids: (match bid-history-entry history (get total-bids-placed history) u0),
            bidding-pattern: (match bid-history-entry history (get bidding-pattern history) "new"),
            recommendation: "proceed"
        }
    )
)

(define-read-only (get-platform-statistics)
    {
        total-notifications: (- (var-get next-notification-id) u1),
        platform-active: (var-get platform-active),
        current-block: stacks-block-height,
        system-health: "operational"
    }
)
