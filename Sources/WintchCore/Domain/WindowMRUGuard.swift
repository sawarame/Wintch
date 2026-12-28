import Foundation

/// MRU 更新抑止・保護ガードにおいて対象ウィンドウを識別するための値型
public struct WindowMRUNotificationTarget: Equatable, Sendable {
    /// 所有アプリケーションのプロセス ID
    public let pid: Int32

    /// ウィンドウ項目の一意識別子（未特定時は nil）
    public let windowID: String?

    /// CoreGraphics ウィンドウ ID（未特定時は nil）
    public let cgWindowID: UInt32?

    /// MRU 通知対象識別子を初期化する
    /// - Parameters:
    ///   - pid: 所有アプリケーションのプロセス ID
    ///   - windowID: ウィンドウ項目の一意識別子（未特定時は nil）
    ///   - cgWindowID: CoreGraphics ウィンドウ ID（未特定時は nil）
    public init(pid: Int32, windowID: String? = nil, cgWindowID: UInt32? = nil) {
        self.pid = pid
        self.windowID = windowID
        self.cgWindowID = cgWindowID
    }

    /// `WindowEntry` から MRU 通知対象識別子を生成する
    /// - Parameter entry: 元のウィンドウ項目
    public init(entry: WindowEntry) {
        self.pid = entry.pid
        self.windowID = entry.id
        self.cgWindowID = entry.cgWindowID
    }

    /// 別の対象と同一ウィンドウを指すかを厳密判定する（`windowID` または `cgWindowID` のいずれかが一致する場合に true）
    /// - Parameter other: 比較対象の識別子
    /// - Returns: 同一 PID かつウィンドウ識別子が一致する場合は true
    public func matchesWindow(_ other: WindowMRUNotificationTarget) -> Bool {
        guard pid == other.pid else { return false }
        if let lhsWindowID = windowID, let rhsWindowID = other.windowID, lhsWindowID == rhsWindowID {
            return true
        }
        if let lhsCGWindowID = cgWindowID, let rhsCGWindowID = other.cgWindowID, lhsCGWindowID == rhsCGWindowID {
            return true
        }
        return false
    }

    /// 受信した OS 通知対象が本対象に該当するかを判定する
    /// ウィンドウ単位の識別子が双方に存在する場合は同一ウィンドウのみ一致とみなし、
    /// いずれかがアプリ単位（ウィンドウ未特定）の場合に限り PID 一致を安全側の一致とみなす
    /// - Parameter notification: 受信した OS 通知のウィンドウ対象
    /// - Returns: 抑止・照合対象に該当する場合は true
    public func matchesNotification(_ notification: WindowMRUNotificationTarget) -> Bool {
        guard pid == notification.pid else { return false }
        if notification.windowID == nil && notification.cgWindowID == nil {
            return true
        }
        if windowID == nil && cgWindowID == nil {
            return true
        }
        return matchesWindow(notification)
    }

    /// 既存の識別子をベースに、新しく解決された識別子（`ax-*` への解決や `cgWindowID` 補完）を統合した値を返す
    /// - Parameter resolved: フォローアップ等で新たに解決された対象識別子
    /// - Returns: 識別子を最新化・補完した対象（PID が異なる場合は自身をそのまま返す）
    public func merged(with resolved: WindowMRUNotificationTarget) -> WindowMRUNotificationTarget {
        guard pid == resolved.pid else { return self }
        return WindowMRUNotificationTarget(
            pid: pid,
            windowID: resolved.windowID ?? windowID,
            cgWindowID: resolved.cgWindowID ?? cgWindowID
        )
    }
}

/// ステージマネージャ型のライブ前面表示および切り替え確定・別スペースフォローアップ中に遅延到着する OS 通知から
/// MRU 履歴（特に 1 番目・2 番目）を保護するための純粋状態マシン
public struct WindowMRUSuppressionGuard: Equatable, Sendable {
    /// ライブ前面表示終了後または切り替え確定後に設ける対象限定ガードの種別
    public enum GracePeriod: Equatable, Sendable {
        /// キャンセル復元または抑止解除後の猶予期間（直前プレビュー対象・復元先由来の遅延通知のみ抑止）
        case postPreviewEnd(
            suppressedTargets: [WindowMRUNotificationTarget],
            activeFrom: ContinuousClock.Instant,
            until: ContinuousClock.Instant
        )
        /// 切り替え確定後の保護期間（確定対象自身は通し、直前プレビュー対象や `app.activate()`／別スペースフォローアップ中の同アプリ別窓割り込みを抑止）
        case postActivation(
            confirmedTarget: WindowMRUNotificationTarget,
            suppressedTargets: [WindowMRUNotificationTarget],
            suppressSamePIDOtherWindows: Bool,
            isFollowUpInProgress: Bool,
            isConfirmedTargetPriorityActive: Bool,
            activeFrom: ContinuousClock.Instant,
            until: ContinuousClock.Instant
        )
    }

    /// 現在ライブ前面表示セッションが進行中かどうか
    public private(set) var isLivePreviewActive: Bool = false

    /// 現在のライブ前面表示セッションを開始した単調増加時刻（未進行時は nil）
    private var livePreviewStartedAt: ContinuousClock.Instant?

    /// 現在のライブ前面表示セッション中に一時前面化したウィンドウ対象一覧
    public private(set) var previewedTargets: [WindowMRUNotificationTarget] = []

    /// 現在適用中の事後保護期間（未適用時は nil）
    public private(set) var gracePeriod: GracePeriod?

    /// MRU 抑止ガードを初期化する
    public init() {}

    /// ライブ前面表示の実行開始を記録し、対象ウィンドウを事後遅延通知ガード一覧へ登録する
    /// - Parameters:
    ///   - target: ライブ前面表示するウィンドウ対象
    ///   - now: ライブ前面表示を開始した単調増加時刻
    public mutating func beginLivePreview(
        for target: WindowMRUNotificationTarget,
        now: ContinuousClock.Instant = ContinuousClock.now
    ) {
        if !isLivePreviewActive {
            livePreviewStartedAt = now
        }
        isLivePreviewActive = true
        gracePeriod = nil
        appendUniqueTarget(target, to: &previewedTargets)
    }

    /// ライブ前面表示セッションを終了し、直前プレビュー対象および復元先（任意）に限定した猶予ガードへ移行する
    /// - Parameters:
    ///   - additionalSuppressedTarget: キャンセル復元で前面に戻した元ウィンドウ（復元しない場合は nil）
    ///   - now: 現在の単調増加時刻
    ///   - graceDuration: 遅延 OS 通知を吸収する猶予時間
    public mutating func endLivePreview(
        additionalSuppressedTarget: WindowMRUNotificationTarget? = nil,
        now: ContinuousClock.Instant,
        graceDuration: Duration
    ) {
        let wasActive = isLivePreviewActive
        let startedAt = livePreviewStartedAt.map { min($0, now) } ?? now
        var targets = previewedTargets
        isLivePreviewActive = false
        livePreviewStartedAt = nil
        previewedTargets.removeAll()

        if let additionalSuppressedTarget {
            appendUniqueTarget(additionalSuppressedTarget, to: &targets)
        }

        guard (wasActive || !targets.isEmpty), graceDuration > .zero else {
            gracePeriod = nil
            return
        }
        gracePeriod = .postPreviewEnd(
            suppressedTargets: targets,
            activeFrom: startedAt,
            until: now + graceDuration
        )
    }

    /// 切り替え確定（`activateWindow`）を記録し、確定対象自身を保護しつつ直前プレビュー対象および
    /// 必要に応じた同一アプリ別窓への一時フォーカス割り込み通知のみをガードする
    /// - Parameters:
    ///   - confirmedTarget: 切り替え確定先のウィンドウ対象
    ///   - suppressSamePIDOtherWindows: `app.activate()` 並走や別スペースフォローアップに伴い同アプリ別窓の遅延フォーカス通知を抑止する場合は true
    ///   - isFollowUpInProgress: 別スペース切り替えの段階フォローアップが完了するまで保護を維持する場合は true
    ///   - now: 現在の単調増加時刻
    ///   - graceDuration: 遅延 OS 通知および Z オーダー反映遅延を吸収する保護時間
    public mutating func recordConfirmedActivation(
        confirmedTarget: WindowMRUNotificationTarget,
        suppressSamePIDOtherWindows: Bool,
        isFollowUpInProgress: Bool = false,
        now: ContinuousClock.Instant,
        graceDuration: Duration
    ) {
        var inheritedSuppressedTargets: [WindowMRUNotificationTarget] = []
        for target in previewedTargets {
            appendUniqueTarget(target, to: &inheritedSuppressedTargets)
        }
        if let currentGrace = gracePeriod {
            switch currentGrace {
            case let .postPreviewEnd(targets, _, until) where now < until:
                for target in targets {
                    appendUniqueTarget(target, to: &inheritedSuppressedTargets)
                }
            case let .postActivation(_, targets, _, existingFollowUp, _, _, until) where existingFollowUp || now < until:
                for target in targets {
                    appendUniqueTarget(target, to: &inheritedSuppressedTargets)
                }
            case .postPreviewEnd, .postActivation:
                break
            }
        }
        // 確定対象自身の通知は絶対に抑止しないよう一覧から除外する
        inheritedSuppressedTargets.removeAll { $0.matchesWindow(confirmedTarget) }

        let startedAt = livePreviewStartedAt.map { min($0, now) } ?? now
        isLivePreviewActive = false
        livePreviewStartedAt = nil
        previewedTargets.removeAll()

        guard isFollowUpInProgress || graceDuration > .zero else {
            gracePeriod = nil
            return
        }
        gracePeriod = .postActivation(
            confirmedTarget: confirmedTarget,
            suppressedTargets: inheritedSuppressedTargets,
            suppressSamePIDOtherWindows: suppressSamePIDOtherWindows,
            isFollowUpInProgress: isFollowUpInProgress,
            isConfirmedTargetPriorityActive: true,
            activeFrom: startedAt,
            until: now + graceDuration
        )
    }

    /// 別スペース切り替えの段階フォローアップ完了を記録し、必要に応じて確定先の最新識別子（`ax-*` / `cgWindowID`）を
    /// 補完・同期したうえで完了時点からの短い猶予期間へ移行する
    /// - Parameters:
    ///   - resolvedTarget: フォローアップ内で新たに解決された確定先ウィンドウ対象（未解決のまま終了時は nil）
    ///   - now: フォローアップ完了時点の単調増加時刻
    ///   - graceDuration: フォローアップ完了後に遅延 OS 通知を吸収する猶予時間
    public mutating func completeActivationFollowUp(
        resolvedTarget: WindowMRUNotificationTarget? = nil,
        now: ContinuousClock.Instant,
        graceDuration: Duration
    ) {
        guard case let .postActivation(
            existingConfirmedTarget,
            existingSuppressedTargets,
            suppressSamePIDOtherWindows,
            isFollowUpInProgress,
            isConfirmedTargetPriorityActive,
            activeFrom,
            existingUntil
        ) = gracePeriod,
              isFollowUpInProgress else {
            return
        }

        let updatedConfirmedTarget: WindowMRUNotificationTarget
        if let resolvedTarget {
            updatedConfirmedTarget = existingConfirmedTarget.merged(with: resolvedTarget)
        } else {
            updatedConfirmedTarget = existingConfirmedTarget
        }

        var updatedSuppressedTargets = existingSuppressedTargets
        updatedSuppressedTargets.removeAll { $0.matchesWindow(updatedConfirmedTarget) }

        let extendedUntil = max(existingUntil, now + graceDuration)
        gracePeriod = .postActivation(
            confirmedTarget: updatedConfirmedTarget,
            suppressedTargets: updatedSuppressedTargets,
            suppressSamePIDOtherWindows: suppressSamePIDOtherWindows,
            isFollowUpInProgress: false,
            isConfirmedTargetPriorityActive: isConfirmedTargetPriorityActive,
            activeFrom: activeFrom,
            until: extendedUntil
        )
    }

    /// ガードを通過した別ウィンドウへの正当なアクティブ化通知を受理した際、
    /// 切り替え確定直後の最前面ウィンドウ優先状態および以降のフォローアップ保護を即時解除してユーザー操作を反映させる
    /// ただし受理時刻より前に発生済みだった一時割り込み通知の遅延完了は引き続き抑止できるよう履歴終端を現在時刻へクランプする
    /// - Parameters:
    ///   - notification: 受理されたアクティブ化通知の対象ウィンドウ
    ///   - now: 現在の単調増加時刻
    public mutating func noteAcceptedUserActivation(
        of notification: WindowMRUNotificationTarget,
        now: ContinuousClock.Instant
    ) {
        guard case let .postActivation(
            confirmedTarget,
            suppressedTargets,
            suppressSamePIDOtherWindows,
            isFollowUpInProgress,
            isConfirmedTargetPriorityActive,
            activeFrom,
            until
        ) = gracePeriod else {
            return
        }
        guard isFollowUpInProgress || now < until else {
            return
        }
        // 確定対象自身とは別のウィンドウへユーザーが明示的に切り替えた場合は、確定対象の優先保護と以降の抑止を解除する
        guard !confirmedTarget.matchesWindow(notification) else {
            return
        }
        guard isConfirmedTargetPriorityActive || isFollowUpInProgress || suppressSamePIDOtherWindows else {
            return
        }
        let clampedUntil = max(activeFrom, now)
        gracePeriod = .postActivation(
            confirmedTarget: confirmedTarget,
            suppressedTargets: suppressedTargets,
            suppressSamePIDOtherWindows: suppressSamePIDOtherWindows,
            isFollowUpInProgress: false,
            isConfirmedTargetPriorityActive: false,
            activeFrom: activeFrom,
            until: clampedUntil
        )
    }

    /// すべての抑止・保護状態を初期化する
    public mutating func reset() {
        isLivePreviewActive = false
        livePreviewStartedAt = nil
        previewedTargets.removeAll()
        gracePeriod = nil
    }

    /// 指定時刻においてライブ前面表示中または何らかの通知抑止ガードが有効かどうかを返す
    /// - Parameter now: 判定基準時刻
    /// - Returns: ライブ前面表示中、または有効な遅延通知抑止ガードが存在する場合は true
    public func isAnySuppressionActive(now: ContinuousClock.Instant) -> Bool {
        if isLivePreviewActive {
            return true
        }
        guard let gracePeriod else { return false }
        switch gracePeriod {
        case let .postPreviewEnd(suppressedTargets, activeFrom, until):
            return isWithinPeriod(
                timestamp: now,
                activeFrom: activeFrom,
                until: until,
                isOpenEnded: false
            ) && !suppressedTargets.isEmpty
        case let .postActivation(_, suppressedTargets, suppressSamePIDOtherWindows, isFollowUpInProgress, _, activeFrom, until):
            return isWithinPeriod(
                timestamp: now,
                activeFrom: activeFrom,
                until: until,
                isOpenEnded: isFollowUpInProgress
            ) && (!suppressedTargets.isEmpty || suppressSamePIDOtherWindows)
        }
    }

    /// 指定された OS 通知による MRU 更新およびアクティブ遷移通知を抑止すべきか判定する
    /// 通知の発生時刻（`eventTimestamp`）または反映時刻（`now`）のいずれかが抑止対象期間に該当する場合は、
    /// 非同期取得の遅延によって保護期限後に完了した通知であっても抑止する
    /// - Parameters:
    ///   - notification: 受信した OS 通知の対象ウィンドウ識別子
    ///   - eventTimestamp: OS 通知を受信した時点の単調増加時刻（未指定時は反映時刻 `now` のみで判定）
    ///   - now: 反映・判定時点の単調増加時刻
    /// - Returns: MRU 汚染防止のため抑止すべき場合は true、通常どおり受理する場合は false
    public func shouldSuppressNotification(
        _ notification: WindowMRUNotificationTarget,
        eventTimestamp: ContinuousClock.Instant? = nil,
        now: ContinuousClock.Instant
    ) -> Bool {
        if isLivePreviewActive {
            return true
        }
        guard let gracePeriod else { return false }

        switch gracePeriod {
        case let .postPreviewEnd(suppressedTargets, activeFrom, until):
            let isCovered = isAnyTimestampWithinPeriod(
                eventTimestamp: eventTimestamp,
                now: now,
                activeFrom: activeFrom,
                until: until,
                isOpenEnded: false
            )
            guard isCovered else { return false }
            return suppressedTargets.contains { $0.matchesNotification(notification) }

        case let .postActivation(confirmedTarget, suppressedTargets, suppressSamePIDOtherWindows, isFollowUpInProgress, _, activeFrom, until):
            let isCovered = isAnyTimestampWithinPeriod(
                eventTimestamp: eventTimestamp,
                now: now,
                activeFrom: activeFrom,
                until: until,
                isOpenEnded: isFollowUpInProgress
            )
            guard isCovered else { return false }
            // 確定対象自身と一致する通知は抑止せず通す
            if (notification.windowID != nil || notification.cgWindowID != nil),
               confirmedTarget.matchesWindow(notification) {
                return false
            }
            // 直前プレビュー対象由来の遅延通知は抑止する
            if suppressedTargets.contains(where: { $0.matchesNotification(notification) }) {
                return true
            }
            // app.activate() 並走時や別スペースフォローアップ中は同アプリの別ウィンドウ（またはアプリ単位通知）による一瞬の割り込みを抑止する
            if suppressSamePIDOtherWindows && notification.pid == confirmedTarget.pid {
                return true
            }
            return false
        }
    }

    /// 切り替え確定直後の保護期間内（フォローアップ中を含む）に限り、
    /// WindowServer の Z オーダー反映遅延を吸収するための確定先ウィンドウ対象を返す
    /// - Parameter now: 判定基準時刻
    /// - Returns: 保護期間内の確定先ウィンドウ対象（対象外・優先解除済み・期限切れ時は nil）
    public func activeConfirmedTarget(now: ContinuousClock.Instant) -> WindowMRUNotificationTarget? {
        guard case let .postActivation(
            confirmedTarget,
            _,
            _,
            isFollowUpInProgress,
            isConfirmedTargetPriorityActive,
            activeFrom,
            until
        ) = gracePeriod,
              isConfirmedTargetPriorityActive,
              isWithinPeriod(
                  timestamp: now,
                  activeFrom: activeFrom,
                  until: until,
                  isOpenEnded: isFollowUpInProgress
              ) else {
            return nil
        }
        return confirmedTarget
    }

    /// 通知発生時刻または反映時刻のいずれかが抑止対象期間に該当するか判定する
    /// - Parameters:
    ///   - eventTimestamp: 通知受信時の単調増加時刻（任意）
    ///   - now: 反映・判定時の単調増加時刻
    ///   - activeFrom: 保護期間の開始時刻
    ///   - until: 保護期間の終了時刻
    ///   - isOpenEnded: フォローアップ進行中など終了未確定の期間か
    /// - Returns: いずれかの時刻が保護期間内であれば true
    private func isAnyTimestampWithinPeriod(
        eventTimestamp: ContinuousClock.Instant?,
        now: ContinuousClock.Instant,
        activeFrom: ContinuousClock.Instant,
        until: ContinuousClock.Instant,
        isOpenEnded: Bool
    ) -> Bool {
        if isWithinPeriod(
            timestamp: now,
            activeFrom: activeFrom,
            until: until,
            isOpenEnded: isOpenEnded
        ) {
            return true
        }
        if let eventTimestamp,
           isWithinPeriod(
               timestamp: eventTimestamp,
               activeFrom: activeFrom,
               until: until,
               isOpenEnded: isOpenEnded
           ) {
            return true
        }
        return false
    }

    /// 単一の単調増加時刻が保護期間内に含まれるかを判定する
    /// - Parameters:
    ///   - timestamp: 判定対象の単調増加時刻
    ///   - activeFrom: 保護期間の開始時刻（包含）
    ///   - until: 保護期間の終了時刻（排他）
    ///   - isOpenEnded: フォローアップ進行中により上限未確定かどうか
    /// - Returns: 期間内であれば true
    private func isWithinPeriod(
        timestamp: ContinuousClock.Instant,
        activeFrom: ContinuousClock.Instant,
        until: ContinuousClock.Instant,
        isOpenEnded: Bool
    ) -> Bool {
        guard timestamp >= activeFrom else {
            return false
        }
        if isOpenEnded {
            return true
        }
        return timestamp < until
    }

    /// 配列内に同一ウィンドウ対象が存在しない場合のみ追加する
    /// - Parameters:
    ///   - target: 追加する対象識別子
    ///   - targets: 追加先の配列
    private func appendUniqueTarget(
        _ target: WindowMRUNotificationTarget,
        to targets: inout [WindowMRUNotificationTarget]
    ) {
        if let existingIndex = targets.firstIndex(where: { $0.matchesWindow(target) }) {
            // 既存要素に欠けていた識別子（cgWindowID 等）があれば最新情報で補完する
            let existing = targets[existingIndex]
            targets[existingIndex] = WindowMRUNotificationTarget(
                pid: existing.pid,
                windowID: existing.windowID ?? target.windowID,
                cgWindowID: existing.cgWindowID ?? target.cgWindowID
            )
            return
        }
        targets.append(target)
    }
}
