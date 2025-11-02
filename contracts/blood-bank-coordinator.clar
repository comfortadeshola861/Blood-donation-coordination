;; Blood Bank Coordination System
;; Network coordinating donor recruitment, inventory management, and emergency distribution

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-donor-not-found (err u101))
(define-constant err-insufficient-supply (err u102))
(define-constant err-invalid-blood-type (err u103))
(define-constant err-donor-exists (err u104))
(define-constant err-request-not-found (err u105))
(define-constant err-already-fulfilled (err u106))
(define-constant err-invalid-amount (err u107))
(define-constant err-donation-too-soon (err u108))

;; Blood type codes
(define-constant blood-type-a-pos u1)
(define-constant blood-type-a-neg u2)
(define-constant blood-type-b-pos u3)
(define-constant blood-type-b-neg u4)
(define-constant blood-type-ab-pos u5)
(define-constant blood-type-ab-neg u6)
(define-constant blood-type-o-pos u7)
(define-constant blood-type-o-neg u8)

;; Request status
(define-constant status-pending u1)
(define-constant status-fulfilled u2)
(define-constant status-cancelled u3)

;; Data Variables
(define-data-var total-donors uint u0)
(define-data-var total-donations uint u0)
(define-data-var total-units-donated uint u0)
(define-data-var total-emergency-requests uint u0)

;; Data Maps
(define-map donors
  { donor: principal }
  {
    blood-type: uint,
    total-donations: uint,
    last-donation: uint,
    eligible: bool,
    registered-at: uint
  }
)

(define-map blood-inventory
  { blood-type: uint }
  { units: uint, reserved: uint }
)

(define-map donation-records
  { donation-id: uint }
  {
    donor: principal,
    blood-type: uint,
    units: uint,
    donation-date: uint,
    location: (string-ascii 100)
  }
)

(define-map emergency-requests
  { request-id: uint }
  {
    requester: principal,
    blood-type: uint,
    units-needed: uint,
    units-fulfilled: uint,
    status: uint,
    priority: uint,
    requested-at: uint,
    fulfilled-at: uint
  }
)

(define-map distribution-logs
  { distribution-id: uint }
  {
    request-id: uint,
    facility: principal,
    blood-type: uint,
    units: uint,
    distributed-at: uint
  }
)

;; Private Functions
(define-private (is-valid-blood-type (blood-type uint))
  (and (>= blood-type blood-type-a-pos) (<= blood-type blood-type-o-neg))
)

(define-private (can-donate (donor principal))
  (match (map-get? donors { donor: donor })
    donor-data
      (and
        (get eligible donor-data)
        (> block-height (+ (get last-donation donor-data) u4320)) ;; ~30 days
      )
    false
  )
)

;; Read-only Functions
(define-read-only (get-donor (donor principal))
  (map-get? donors { donor: donor })
)

(define-read-only (get-inventory (blood-type uint))
  (default-to
    { units: u0, reserved: u0 }
    (map-get? blood-inventory { blood-type: blood-type })
  )
)

(define-read-only (get-available-units (blood-type uint))
  (let
    (
      (inventory (get-inventory blood-type))
    )
    (- (get units inventory) (get reserved inventory))
  )
)

(define-read-only (get-donation-record (donation-id uint))
  (map-get? donation-records { donation-id: donation-id })
)

(define-read-only (get-emergency-request (request-id uint))
  (map-get? emergency-requests { request-id: request-id })
)

(define-read-only (get-distribution-log (distribution-id uint))
  (map-get? distribution-logs { distribution-id: distribution-id })
)

(define-read-only (get-total-donors)
  (var-get total-donors)
)

(define-read-only (get-total-donations)
  (var-get total-donations)
)

(define-read-only (get-total-units-donated)
  (var-get total-units-donated)
)

(define-read-only (get-total-emergency-requests)
  (var-get total-emergency-requests)
)

(define-read-only (is-donor-eligible (donor principal))
  (can-donate donor)
)

;; Public Functions
(define-public (register-donor (blood-type uint))
  (begin
    (asserts! (is-valid-blood-type blood-type) err-invalid-blood-type)
    (asserts! (is-none (map-get? donors { donor: tx-sender })) err-donor-exists)
    (map-set donors
      { donor: tx-sender }
      {
        blood-type: blood-type,
        total-donations: u0,
        last-donation: u0,
        eligible: true,
        registered-at: block-height
      }
    )
    (var-set total-donors (+ (var-get total-donors) u1))
    (ok true)
  )
)

(define-public (record-donation (donor principal) (units uint) (location (string-ascii 100)))
  (let
    (
      (donor-data (unwrap! (map-get? donors { donor: donor }) err-donor-not-found))
      (blood-type (get blood-type donor-data))
      (donation-id (var-get total-donations))
      (current-inventory (get-inventory blood-type))
    )
    (asserts! (can-donate donor) err-donation-too-soon)
    (asserts! (> units u0) err-invalid-amount)
    (map-set donation-records
      { donation-id: donation-id }
      {
        donor: donor,
        blood-type: blood-type,
        units: units,
        donation-date: block-height,
        location: location
      }
    )
    (map-set donors
      { donor: donor }
      (merge donor-data {
        total-donations: (+ (get total-donations donor-data) u1),
        last-donation: block-height
      })
    )
    (map-set blood-inventory
      { blood-type: blood-type }
      { 
        units: (+ (get units current-inventory) units),
        reserved: (get reserved current-inventory)
      }
    )
    (var-set total-donations (+ donation-id u1))
    (var-set total-units-donated (+ (var-get total-units-donated) units))
    (ok donation-id)
  )
)

(define-public (create-emergency-request (blood-type uint) (units-needed uint) (priority uint))
  (let
    (
      (request-id (var-get total-emergency-requests))
    )
    (asserts! (is-valid-blood-type blood-type) err-invalid-blood-type)
    (asserts! (> units-needed u0) err-invalid-amount)
    (map-set emergency-requests
      { request-id: request-id }
      {
        requester: tx-sender,
        blood-type: blood-type,
        units-needed: units-needed,
        units-fulfilled: u0,
        status: status-pending,
        priority: priority,
        requested-at: block-height,
        fulfilled-at: u0
      }
    )
    (var-set total-emergency-requests (+ request-id u1))
    (ok request-id)
  )
)

(define-public (fulfill-request (request-id uint) (units uint))
  (let
    (
      (request (unwrap! (map-get? emergency-requests { request-id: request-id }) err-request-not-found))
      (blood-type (get blood-type request))
      (available (get-available-units blood-type))
      (current-inventory (get-inventory blood-type))
    )
    (asserts! (is-eq (get status request) status-pending) err-already-fulfilled)
    (asserts! (>= available units) err-insufficient-supply)
    (asserts! (> units u0) err-invalid-amount)
    (map-set blood-inventory
      { blood-type: blood-type }
      {
        units: (- (get units current-inventory) units),
        reserved: (get reserved current-inventory)
      }
    )
    (let
      (
        (new-fulfilled (+ (get units-fulfilled request) units))
        (is-complete (>= new-fulfilled (get units-needed request)))
      )
      (map-set emergency-requests
        { request-id: request-id }
        (merge request {
          units-fulfilled: new-fulfilled,
          status: (if is-complete status-fulfilled status-pending),
          fulfilled-at: (if is-complete block-height (get fulfilled-at request))
        })
      )
      (ok units)
    )
  )
)

(define-public (distribute-blood (request-id uint) (facility principal) (units uint))
  (let
    (
      (request (unwrap! (map-get? emergency-requests { request-id: request-id }) err-request-not-found))
      (blood-type (get blood-type request))
      (distribution-id (var-get total-donations))
    )
    (asserts! (> units u0) err-invalid-amount)
    (try! (fulfill-request request-id units))
    (map-set distribution-logs
      { distribution-id: distribution-id }
      {
        request-id: request-id,
        facility: facility,
        blood-type: blood-type,
        units: units,
        distributed-at: block-height
      }
    )
    (ok distribution-id)
  )
)

(define-public (reserve-units (blood-type uint) (units uint))
  (let
    (
      (current-inventory (get-inventory blood-type))
      (available (get-available-units blood-type))
    )
    (asserts! (is-valid-blood-type blood-type) err-invalid-blood-type)
    (asserts! (>= available units) err-insufficient-supply)
    (map-set blood-inventory
      { blood-type: blood-type }
      {
        units: (get units current-inventory),
        reserved: (+ (get reserved current-inventory) units)
      }
    )
    (ok true)
  )
)

(define-public (release-reservation (blood-type uint) (units uint))
  (let
    (
      (current-inventory (get-inventory blood-type))
    )
    (asserts! (is-valid-blood-type blood-type) err-invalid-blood-type)
    (asserts! (>= (get reserved current-inventory) units) err-invalid-amount)
    (map-set blood-inventory
      { blood-type: blood-type }
      {
        units: (get units current-inventory),
        reserved: (- (get reserved current-inventory) units)
      }
    )
    (ok true)
  )
)

(define-public (update-donor-eligibility (donor principal) (eligible bool))
  (let
    (
      (donor-data (unwrap! (map-get? donors { donor: donor }) err-donor-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (map-set donors
      { donor: donor }
      (merge donor-data { eligible: eligible })
    )
    (ok true)
  )
)

(define-public (cancel-emergency-request (request-id uint))
  (let
    (
      (request (unwrap! (map-get? emergency-requests { request-id: request-id }) err-request-not-found))
    )
    (asserts! (is-eq tx-sender (get requester request)) err-not-authorized)
    (asserts! (is-eq (get status request) status-pending) err-already-fulfilled)
    (map-set emergency-requests
      { request-id: request-id }
      (merge request { status: status-cancelled })
    )
    (ok true)
  )
)

