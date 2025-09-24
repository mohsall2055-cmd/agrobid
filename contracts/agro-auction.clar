;; AgroBid Agricultural Supply Auction Contract
;; Transparent bidding platform for agricultural inputs on Stacks blockchain

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-AUCTION-ENDED (err u104))
(define-constant ERR-AUCTION-NOT-ENDED (err u105))
(define-constant ERR-BID-TOO-LOW (err u106))
(define-constant ERR-ALREADY-CLAIMED (err u107))
(define-constant ERR-NO-BIDS (err u108))

;; Data Variables
(define-data-var next-auction-id uint u1)
(define-data-var platform-fee-rate uint u250) ;; 2.5% fee
(define-data-var min-auction-duration uint u1440) ;; Minimum 1440 blocks (~24 hours)

;; Data Maps
(define-map auctions
    { auction-id: uint }
    {
        supplier: principal,
        item-name: (string-utf8 100),
        item-description: (string-utf8 500),
        category: (string-utf8 50),
        quantity: uint,
        unit: (string-utf8 20),
        reserve-price: uint,
        current-highest-bid: uint,
        highest-bidder: (optional principal),
        auction-end-block: uint,
        status: (string-ascii 20),
        total-bids: uint,
        created-at: uint
    }
)

(define-map auction-bids
    { auction-id: uint, bidder: principal }
    {
        bid-amount: uint,
        bid-time: uint,
        active: bool
    }
)

(define-map supplier-stats
    { supplier: principal }
    {
        total-auctions: uint,
        successful-auctions: uint,
        total-revenue: uint,
        reputation-score: uint
    }
)

(define-map bidder-stats
    { bidder: principal }
    {
        total-bids: uint,
        successful-bids: uint,
        total-spent: uint
    }
)

;; Private Functions
(define-private (is-auction-active (auction-id uint))
    (match (map-get? auctions { auction-id: auction-id })
        auction (and
                    (is-eq (get status auction) "active")
                    (> (get auction-end-block auction) stacks-block-height)
                )
        false
    )
)

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount (var-get platform-fee-rate)) u10000)
)

(define-private (update-supplier-stats (supplier principal) (revenue uint))
    (let (
        (current-stats (default-to 
            { total-auctions: u0, successful-auctions: u0, total-revenue: u0, reputation-score: u0 }
            (map-get? supplier-stats { supplier: supplier })
        ))
    )
        (map-set supplier-stats
            { supplier: supplier }
            {
                total-auctions: (+ (get total-auctions current-stats) u1),
                successful-auctions: (+ (get successful-auctions current-stats) u1),
                total-revenue: (+ (get total-revenue current-stats) revenue),
                reputation-score: (if (> (+ (get reputation-score current-stats) u5) u100) u100 (+ (get reputation-score current-stats) u5))
            }
        )
    )
)

(define-private (update-bidder-stats (bidder principal) (amount uint))
    (let (
        (current-stats (default-to 
            { total-bids: u0, successful-bids: u0, total-spent: u0 }
            (map-get? bidder-stats { bidder: bidder })
        ))
    )
        (map-set bidder-stats
            { bidder: bidder }
            {
                total-bids: (+ (get total-bids current-stats) u1),
                successful-bids: (+ (get successful-bids current-stats) u1),
                total-spent: (+ (get total-spent current-stats) amount)
            }
        )
    )
)

;; Public Functions
(define-public (create-auction 
    (item-name (string-utf8 100))
    (item-description (string-utf8 500))
    (category (string-utf8 50))
    (quantity uint)
    (unit (string-utf8 20))
    (reserve-price uint)
    (duration-blocks uint)
)
    (let ((auction-id (var-get next-auction-id)))
        (asserts! (> quantity u0) ERR-INVALID-AMOUNT)
        (asserts! (> reserve-price u0) ERR-INVALID-AMOUNT)
        (asserts! (>= duration-blocks (var-get min-auction-duration)) ERR-INVALID-AMOUNT)
        (asserts! (> (len item-name) u0) ERR-INVALID-AMOUNT)
        
        (map-set auctions
            { auction-id: auction-id }
            {
                supplier: tx-sender,
                item-name: item-name,
                item-description: item-description,
                category: category,
                quantity: quantity,
                unit: unit,
                reserve-price: reserve-price,
                current-highest-bid: u0,
                highest-bidder: none,
                auction-end-block: (+ stacks-block-height duration-blocks),
                status: "active",
                total-bids: u0,
                created-at: stacks-block-height
            }
        )
        
        ;; Update supplier stats
        (let (
            (current-stats (default-to 
                { total-auctions: u0, successful-auctions: u0, total-revenue: u0, reputation-score: u0 }
                (map-get? supplier-stats { supplier: tx-sender })
            ))
        )
            (map-set supplier-stats
                { supplier: tx-sender }
                (merge current-stats { total-auctions: (+ (get total-auctions current-stats) u1) })
            )
        )
        
        (var-set next-auction-id (+ auction-id u1))
        (ok auction-id)
    )
)

(define-public (place-bid (auction-id uint) (bid-amount uint))
    (let (
        (auction (unwrap! (map-get? auctions { auction-id: auction-id }) ERR-NOT-FOUND))
        (current-bid (map-get? auction-bids { auction-id: auction-id, bidder: tx-sender }))
    )
        (asserts! (is-auction-active auction-id) ERR-AUCTION-ENDED)
        (asserts! (> bid-amount (get current-highest-bid auction)) ERR-BID-TOO-LOW)
        (asserts! (>= bid-amount (get reserve-price auction)) ERR-BID-TOO-LOW)
        
        ;; Record the bid
        (map-set auction-bids
            { auction-id: auction-id, bidder: tx-sender }
            {
                bid-amount: bid-amount,
                bid-time: stacks-block-height,
                active: true
            }
        )
        
        ;; Update auction with new highest bid
        (map-set auctions
            { auction-id: auction-id }
            (merge auction {
                current-highest-bid: bid-amount,
                highest-bidder: (some tx-sender),
                total-bids: (+ (get total-bids auction) u1)
            })
        )
        
        ;; Update bidder stats
        (let (
            (current-stats (default-to 
                { total-bids: u0, successful-bids: u0, total-spent: u0 }
                (map-get? bidder-stats { bidder: tx-sender })
            ))
        )
            (map-set bidder-stats
                { bidder: tx-sender }
                (merge current-stats { total-bids: (+ (get total-bids current-stats) u1) })
            )
        )
        
        (ok true)
    )
)

(define-public (close-auction (auction-id uint))
    (let ((auction (unwrap! (map-get? auctions { auction-id: auction-id }) ERR-NOT-FOUND)))
        (asserts! (is-eq (get supplier auction) tx-sender) ERR-UNAUTHORIZED)
        (asserts! (<= (get auction-end-block auction) stacks-block-height) ERR-AUCTION-NOT-ENDED)
        (asserts! (is-eq (get status auction) "active") ERR-ALREADY-CLAIMED)
        
        (let (
            (winning-bid (get current-highest-bid auction))
            (winner (get highest-bidder auction))
        )
            (if (> winning-bid u0)
                (begin
                    ;; Update auction status to completed
                    (map-set auctions
                        { auction-id: auction-id }
                        (merge auction { status: "completed" })
                    )
                    
                    ;; Update stats for supplier and winner
                    (update-supplier-stats (get supplier auction) winning-bid)
                    
                    (match winner
                        winning-bidder (update-bidder-stats winning-bidder winning-bid)
                        false
                    )
                    
                    (ok { winner: winner, winning-bid: winning-bid })
                )
                ;; No bids received
                (begin
                    (map-set auctions
                        { auction-id: auction-id }
                        (merge auction { status: "expired" })
                    )
                    (ok { winner: none, winning-bid: u0 })
                )
            )
        )
    )
)

;; Read-only Functions
(define-read-only (get-auction-info (auction-id uint))
    (map-get? auctions { auction-id: auction-id })
)

(define-read-only (get-bid-info (auction-id uint) (bidder principal))
    (map-get? auction-bids { auction-id: auction-id, bidder: bidder })
)

(define-read-only (get-supplier-stats (supplier principal))
    (map-get? supplier-stats { supplier: supplier })
)

(define-read-only (get-bidder-stats (bidder principal))
    (map-get? bidder-stats { bidder: bidder })
)

(define-read-only (get-active-auctions-count)
    (- (var-get next-auction-id) u1)
)

(define-read-only (is-auction-ended (auction-id uint))
    (match (map-get? auctions { auction-id: auction-id })
        auction (>= stacks-block-height (get auction-end-block auction))
        false
    )
)

(define-read-only (get-winning-bid (auction-id uint))
    (match (map-get? auctions { auction-id: auction-id })
        auction (if (> (get current-highest-bid auction) u0)
                    (some {
                        bidder: (get highest-bidder auction),
                        amount: (get current-highest-bid auction),
                        auction-ended: (>= stacks-block-height (get auction-end-block auction))
                    })
                    none
                )
        none
    )
)

(define-read-only (get-contract-stats)
    {
        total-auctions: (- (var-get next-auction-id) u1),
        platform-fee-rate: (var-get platform-fee-rate),
        min-auction-duration: (var-get min-auction-duration),
        current-block: stacks-block-height
    }
)
