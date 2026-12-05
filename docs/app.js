/**
 * Wintch 紹介ページ メインスクリプト
 * - 5 言語切替・URL パラメータ・ブラウザ言語自動判定
 * - システム／ライト／ダーク テーマ切替
 * - GitHub Releases API からの最新バージョン・DMG ダウンロード URL 動的取得（フォールバック付き）
 * - インタラクティブ Showcase（通常スイッチャー 4 形式＋グルーピング＋スピナー終了／検索ランチャー 3 形式／4 メニュー設定画面）
 * - ワンクリック コマンドコピー機能
 */
(function () {
  "use strict";

  const I18N = window.WintchI18n;
  if (!I18N) return;

  const RELEASES_API_URL = "https://api.github.com/repos/sawarame/Wintch/releases/latest";
  const RELEASES_PAGE_URL = "https://github.com/sawarame/Wintch/releases/latest";
  const FALLBACK_VERSION = "v0.6.0";
  const VERSION_CACHE_KEY = "wintch-docs-latest-release";
  const VERSION_CACHE_TTL_MS = 10 * 60 * 1000;

  /** デモ用ウィンドウデータ（MRU 順） */
  const INITIAL_WINDOWS = [
    {
      id: "w1",
      app: "Ghostty",
      code: "G",
      badgeClass: "badge-ghostty",
      thumbClass: "thumb-terminal",
      title: "~/dev/Wintch — swift test",
    },
    {
      id: "w2",
      app: "Safari",
      code: "S",
      badgeClass: "badge-safari",
      thumbClass: "thumb-browser",
      title: "Wintch — GitHub Releases",
    },
    {
      id: "w3",
      app: "Xcode",
      code: "X",
      badgeClass: "badge-xcode",
      thumbClass: "thumb-code",
      title: "SwitcherListView.swift — Wintch",
    },
    {
      id: "w4",
      app: "Safari",
      code: "S",
      badgeClass: "badge-safari",
      thumbClass: "thumb-browser",
      title: "Apple Developer Documentation — AXUIElement",
    },
    {
      id: "w5",
      app: "Slack",
      code: "#",
      badgeClass: "badge-slack",
      thumbClass: "thumb-chat",
      title: "#dev-macos — Release Notes",
    },
    {
      id: "w6",
      app: "Finder",
      code: "F",
      badgeClass: "badge-finder",
      thumbClass: "thumb-finder",
      title: "Applications",
    },
  ];

  /** 検索ランチャー用の起動可能インストール済みアプリ候補 */
  const LAUNCHABLE_APPS = [
    {
      id: "app-notes",
      names: { en: "Notes", ja: "メモ", "zh-Hans": "备忘录", "zh-Hant": "備忘錄", ko: "메모" },
      alias: "Notes",
      code: "N",
      badgeClass: "badge-notes",
    },
    {
      id: "app-settings",
      names: {
        en: "System Settings",
        ja: "システム設定",
        "zh-Hans": "系统设置",
        "zh-Hant": "系統設定",
        ko: "시스템 설정",
      },
      alias: "System Settings",
      code: "⚙",
      badgeClass: "badge-settings",
    },
    {
      id: "app-calc",
      names: { en: "Calculator", ja: "計算機", "zh-Hans": "计算器", "zh-Hant": "計算機", ko: "계산기" },
      alias: "Calculator",
      code: "=",
      badgeClass: "badge-calc",
    },
    {
      id: "app-finder",
      names: { en: "Finder", ja: "Finder", "zh-Hans": "访达", "zh-Hant": "Finder", ko: "Finder" },
      alias: "Finder",
      code: "F",
      badgeClass: "badge-finder",
    },
    {
      id: "app-safari",
      names: { en: "Safari", ja: "Safari", "zh-Hans": "Safari 浏览器", "zh-Hant": "Safari", ko: "Safari" },
      alias: "Safari",
      code: "S",
      badgeClass: "badge-safari",
    },
  ];

  /** アプリケーション全体の状態 */
  const state = {
    locale: I18N.resolveInitialLocale(),
    themeChoice: loadThemeChoice(),
    releaseVersion: FALLBACK_VERSION,
    downloadUrl: RELEASES_PAGE_URL,
    activeTab: "switcher",
    // 通常スイッチャーデモ状態
    switcherStyle: "list", // "list" | "icon" | "capture" | "stageManager"
    switcherGrouped: true,
    windows: INITIAL_WINDOWS.map(cloneObject),
    selectedIndex: 1, // 初期選択は MRU 2 番目
    closingId: null,
    // 検索ランチャーデモ状態
    launcherStyle: "list", // "list" | "capture" | "stageManager"
    launcherGrouped: true,
    launcherQuery: "note",
    launcherSelectedIndex: 0,
    // 設定画面デモ状態
    settingsTab: "general", // "general" | "switcher" | "launcher" | "system"
  };

  /** 単純オブジェクトを浅く複製する */
  function cloneObject(obj) {
    return Object.assign({}, obj);
  }

  /**
   * 現在の言語に対応する翻訳文字列を取得する
   * @param {string} key 翻訳キー
   * @returns {string} ローカライズ文字列
   */
  function t(key) {
    const dict = I18N.MESSAGES[state.locale] || I18N.MESSAGES.en;
    if (Object.prototype.hasOwnProperty.call(dict, key)) return dict[key];
    return I18N.MESSAGES.en[key] || key;
  }

  /** HTML 特殊文字をエスケープする */
  function escapeHtml(str) {
    return String(str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  /* ========================================================================
     1. テーマ管理（system / light / dark）
     ======================================================================== */

  function loadThemeChoice() {
    try {
      const saved = localStorage.getItem("wintch-docs-theme");
      if (saved === "light" || saved === "dark" || saved === "system") return saved;
    } catch (_err) {
      // 無視
    }
    return "system";
  }

  function applyTheme(choice) {
    state.themeChoice = choice;
    const prefersDark =
      window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
    const resolved = choice === "system" ? (prefersDark ? "dark" : "light") : choice;
    document.documentElement.setAttribute("data-theme-choice", choice);
    document.documentElement.setAttribute("data-theme", resolved);

    try {
      localStorage.setItem("wintch-docs-theme", choice);
    } catch (_err) {
      // localStorage 無効環境では保存をスキップ
    }
    updateThemeButtonTitle();
  }

  function updateThemeButtonTitle() {
    const btn = document.getElementById("theme-toggle");
    if (!btn) return;
    const labelKey =
      state.themeChoice === "dark"
        ? "common.themeDark"
        : state.themeChoice === "light"
          ? "common.themeLight"
          : "common.themeSystem";
    const label = t(labelKey);
    btn.setAttribute("title", label);
    btn.setAttribute("aria-label", label);
  }

  /* ========================================================================
     2. 多言語反映・バージョン表記更新
     ======================================================================== */

  function applyLocale(locale, persist) {
    const normalized = I18N.normalizeLocale(locale) || "en";
    state.locale = normalized;
    document.documentElement.lang = normalized;

    if (persist) {
      try {
        localStorage.setItem("wintch-docs-locale", normalized);
      } catch (_err) {
        // 無視
      }
      try {
        const url = new URL(window.location.href);
        url.searchParams.set("lang", normalized);
        window.history.replaceState(null, "", url.toString());
      } catch (_err) {
        // file:// 等では無視
      }
    }

    // ページタイトル・meta description を更新
    document.title = t("meta.title");
    const descMeta = document.querySelector('meta[name="description"]');
    if (descMeta) descMeta.setAttribute("content", t("meta.description"));

    // すべての data-i18n 要素を更新
    const nodes = document.querySelectorAll("[data-i18n]");
    for (let i = 0; i < nodes.length; i += 1) {
      const key = nodes[i].getAttribute("data-i18n");
      nodes[i].textContent = t(key);
    }

    // 言語ドロップダウン表示を更新
    const labelEl = document.getElementById("current-locale-label");
    if (labelEl) {
      labelEl.textContent = I18N.LOCALE_LABELS[normalized] || "English";
    }
    const options = document.querySelectorAll(".locale-option[data-locale]");
    for (let i = 0; i < options.length; i += 1) {
      const isCurrent = options[i].getAttribute("data-locale") === normalized;
      options[i].setAttribute("aria-checked", isCurrent ? "true" : "false");
    }

    updateThemeButtonTitle();
    updateVersionUI();
    initCopyButtonIcons();
    renderShowcase();
  }

  function updateVersionUI() {
    const versionNodes = document.querySelectorAll("[data-version-text]");
    for (let i = 0; i < versionNodes.length; i += 1) {
      versionNodes[i].textContent = state.releaseVersion;
    }

    const downloadLabels = document.querySelectorAll("[data-download-label]");
    const labelText = state.releaseVersion
      ? t("hero.downloadWithVersion").replace("{version}", state.releaseVersion)
      : t("hero.downloadFallback");
    for (let i = 0; i < downloadLabels.length; i += 1) {
      downloadLabels[i].textContent = labelText;
    }

    const downloadLinks = document.querySelectorAll("[data-download-link]");
    for (let i = 0; i < downloadLinks.length; i += 1) {
      downloadLinks[i].setAttribute("href", state.downloadUrl);
    }
  }

  /**
   * GitHub Releases API から最新安定版バージョンおよび DMG ダウンロード URL を取得する
   * レート制限回避のため sessionStorage に短時間キャッシュし、失敗時は安全にフォールバックする
   */
  async function fetchLatestRelease() {
    try {
      const cachedRaw = sessionStorage.getItem(VERSION_CACHE_KEY);
      if (cachedRaw) {
        const cached = JSON.parse(cachedRaw);
        if (cached && Date.now() - cached.fetchedAt < VERSION_CACHE_TTL_MS && cached.tagName) {
          state.releaseVersion = cached.tagName;
          state.downloadUrl = cached.downloadUrl || RELEASES_PAGE_URL;
          updateVersionUI();
          if (state.activeTab === "settings" && state.settingsTab === "system") {
            renderShowcase();
          }
          return;
        }
      }
    } catch (_err) {
      // キャッシュ読み取り不可時は直接取得する
    }

    try {
      const res = await fetch(RELEASES_API_URL, {
        headers: { Accept: "application/vnd.github+json" },
      });
      if (!res.ok) return;
      const data = await res.json();
      if (!data || !data.tag_name) return;

      const tagName = String(data.tag_name).trim();
      let downloadUrl =
        typeof data.html_url === "string" && data.html_url.startsWith("https://github.com/")
          ? data.html_url
          : RELEASES_PAGE_URL;

      // DMG アセットが存在すれば直接ダウンロード URL を優先する
      if (Array.isArray(data.assets)) {
        const dmgAsset = data.assets.find(function (asset) {
          return (
            asset &&
            typeof asset.name === "string" &&
            asset.name.endsWith(".dmg") &&
            typeof asset.browser_download_url === "string" &&
            asset.browser_download_url.startsWith("https://github.com/")
          );
        });
        if (dmgAsset) {
          downloadUrl = dmgAsset.browser_download_url;
        }
      }

      state.releaseVersion = tagName;
      state.downloadUrl = downloadUrl;
      updateVersionUI();
      if (state.activeTab === "settings" && state.settingsTab === "system") {
        renderShowcase();
      }

      try {
        sessionStorage.setItem(
          VERSION_CACHE_KEY,
          JSON.stringify({ tagName: tagName, downloadUrl: downloadUrl, fetchedAt: Date.now() })
        );
      } catch (_err) {
        // 無視
      }
    } catch (_err) {
      // オフラインや API エラー時はフォールバック表記を維持する
    }
  }

  /* ========================================================================
     3. コピーボタン制御
     ======================================================================== */

  const COPY_ICON_SVG =
    '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/></svg>';
  const CHECK_ICON_SVG =
    '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>';

  function initCopyButtonIcons() {
    const buttons = document.querySelectorAll("[data-copy]");
    for (let i = 0; i < buttons.length; i += 1) {
      const btn = buttons[i];
      const statusWrap = btn.querySelector(".copy-status-wrap");
      if (statusWrap && !btn.classList.contains("is-copied")) {
        statusWrap.innerHTML = COPY_ICON_SVG;
      }
      btn.setAttribute("title", t("common.copyCommand"));
      btn.setAttribute("aria-label", t("common.copyCommand") + ": " + btn.getAttribute("data-copy"));
    }
  }

  function copyTextToClipboard(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text);
    }
    return new Promise(function (resolve, reject) {
      try {
        const area = document.createElement("textarea");
        area.value = text;
        area.setAttribute("readonly", "");
        area.style.position = "fixed";
        area.style.opacity = "0";
        document.body.appendChild(area);
        area.select();
        document.execCommand("copy");
        document.body.removeChild(area);
        resolve();
      } catch (err) {
        reject(err);
      }
    });
  }

  function handleCopyClick(btn) {
    const text = btn.getAttribute("data-copy");
    if (!text) return;
    copyTextToClipboard(text)
      .then(function () {
        btn.classList.add("is-copied");
        const statusWrap = btn.querySelector(".copy-status-wrap");
        if (statusWrap) statusWrap.innerHTML = CHECK_ICON_SVG;

        const live = document.getElementById("live-status");
        if (live) live.textContent = t("common.copied");

        window.setTimeout(function () {
          btn.classList.remove("is-copied");
          if (statusWrap) statusWrap.innerHTML = COPY_ICON_SVG;
        }, 1800);
      })
      .catch(function () {
        // クリップボード利用不可環境ではエラーを出さず終了する
      });
  }

  /* ========================================================================
     4. インタラクティブ Showcase ロジック（グルーピング・ファジー検索・描画）
     ======================================================================== */

  /** アプリ単位の安定グルーピング（初出アプリ順、各アプリ内は MRU 順維持） */
  function groupWindowsByApp(windows) {
    const groups = [];
    const indexByApp = Object.create(null);
    for (let i = 0; i < windows.length; i += 1) {
      const win = windows[i];
      if (indexByApp[win.app] === undefined) {
        indexByApp[win.app] = groups.length;
        groups.push({
          app: win.app,
          code: win.code,
          badgeClass: win.badgeClass,
          items: [],
        });
      }
      groups[indexByApp[win.app]].items.push(win);
    }
    return groups;
  }

  /** スペース区切り AND ファジー検索（サブシーケンス一致＋ハイライト位置算出） */
  function matchTokens(text, tokens) {
    const lower = text.toLowerCase();
    const matchedIndices = new Set();

    for (let tIdx = 0; tIdx < tokens.length; tIdx += 1) {
      const token = tokens[tIdx];
      // 連続部分一致を優先し、なければサブシーケンス一致を試す
      const directPos = lower.indexOf(token);
      if (directPos !== -1) {
        for (let k = 0; k < token.length; k += 1) {
          matchedIndices.add(directPos + k);
        }
        continue;
      }

      let cursor = 0;
      const positions = [];
      for (let c = 0; c < token.length; c += 1) {
        const found = lower.indexOf(token[c], cursor);
        if (found === -1) return null;
        positions.push(found);
        cursor = found + 1;
      }
      for (let p = 0; p < positions.length; p += 1) {
        matchedIndices.add(positions[p]);
      }
    }
    return matchedIndices;
  }

  /** 一致文字インデックスを <mark class="match-hl"> で装飾した HTML を返す */
  function highlightText(text, tokens) {
    if (!tokens || tokens.length === 0) return escapeHtml(text);
    const lower = text.toLowerCase();
    const highlights = new Set();

    for (let i = 0; i < tokens.length; i += 1) {
      const token = tokens[i];
      const directPos = lower.indexOf(token);
      if (directPos !== -1) {
        for (let k = 0; k < token.length; k += 1) highlights.add(directPos + k);
      } else {
        let cursor = 0;
        const pos = [];
        let ok = true;
        for (let c = 0; c < token.length; c += 1) {
          const found = lower.indexOf(token[c], cursor);
          if (found === -1) {
            ok = false;
            break;
          }
          pos.push(found);
          cursor = found + 1;
        }
        if (ok) {
          for (let p = 0; p < pos.length; p += 1) highlights.add(pos[p]);
        }
      }
    }

    let html = "";
    let inMark = false;
    for (let i = 0; i < text.length; i += 1) {
      const shouldMark = highlights.has(i);
      if (shouldMark && !inMark) {
        html += '<mark class="match-hl">';
        inMark = true;
      } else if (!shouldMark && inMark) {
        html += "</mark>";
        inMark = false;
      }
      html += escapeHtml(text[i]);
    }
    if (inMark) html += "</mark>";
    return html;
  }

  /** ウィンドウ用サムネイル HTML を生成する */
  function renderThumbHtml(win, mini) {
    const cls = mini ? "capture-thumb-box is-mini" : "capture-thumb-box";
    return (
      '<div class="' +
      cls +
      '" aria-hidden="true">' +
      '<div class="capture-thumb-header"><span class="capture-thumb-dot"></span><span class="capture-thumb-dot"></span><span class="capture-thumb-dot"></span></div>' +
      '<div class="capture-thumb-body ' +
      win.thumbClass +
      '">' +
      '<span class="thumb-bar-accent"></span>' +
      '<span class="thumb-bar-wide"></span>' +
      (mini ? "" : '<span class="thumb-bar-short"></span>') +
      "</div>" +
      "</div>"
    );
  }

  /** Showcase 全体を再描画する */
  function renderShowcase() {
    const stage = document.getElementById("showcase-stage");
    if (!stage) return;

    if (state.activeTab === "switcher") {
      stage.innerHTML = renderSwitcherStage();
    } else if (state.activeTab === "launcher") {
      stage.innerHTML = renderLauncherStage();
      bindLauncherInputEvents(stage);
    } else {
      stage.innerHTML = renderSettingsStage();
    }
  }

  /** 通常スイッチャーの現在表示順（グルーピング ON 時はグループ順）を返す */
  function getSwitcherOrderedWindows() {
    if (!state.switcherGrouped) return state.windows;
    const groups = groupWindowsByApp(state.windows);
    const ordered = [];
    for (let g = 0; g < groups.length; g += 1) {
      for (let i = 0; i < groups[g].items.length; i += 1) {
        ordered.push(groups[g].items[i]);
      }
    }
    return ordered;
  }

  /**
   * 現在のビューポート幅と表示形式に応じたスイッチャーグリッドの列数を返す
   * @param {"icon" | "capture"} style 表示形式
   * @returns {number} 1 行あたりの列数
   */
  function getSwitcherGridColumns(style) {
    const width = typeof window !== "undefined" ? window.innerWidth : 1200;
    if (style === "icon") {
      if (width <= 640) return 2;
      if (width <= 900) return 3;
      return 4;
    }
    if (width <= 640) return 1;
    if (width <= 900) return 2;
    return 3;
  }

  /**
   * グルーピング済みアプリ一覧と列数から、2 枚以上ウィンドウを持つアプリのみの行単位背面枠セグメントを算出する
   * @param {Array<{ app: string, items: Array<object> }>} groups アプリ単位のグループ配列
   * @param {number} columns 1 行あたりの列数
   * @param {number} selectedIndex 現在選択中の全体インデックス
   * @returns {Record<number, Array<object>>} 行インデックスをキーとした背面枠セグメント配列マップ
   */
  function buildGridGroupSegmentsByRow(groups, columns, selectedIndex) {
    const safeColumns = Math.max(1, columns);
    const segmentsByRow = Object.create(null);
    let cursor = 0;

    for (let g = 0; g < groups.length; g += 1) {
      const grp = groups[g];
      const count = grp.items.length;
      const groupStart = cursor;
      const groupEnd = groupStart + count - 1;
      cursor += count;

      // 1 枚のみのアプリは単体タイル／カードとして表示し、背面枠の対象外とする
      if (count < 2) continue;

      const isHighlighted = selectedIndex >= groupStart && selectedIndex <= groupEnd;
      const firstRow = Math.floor(groupStart / safeColumns);
      const lastRow = Math.floor(groupEnd / safeColumns);

      for (let row = firstRow; row <= lastRow; row += 1) {
        const rowStartIndex = row * safeColumns;
        const rowEndIndex = rowStartIndex + safeColumns - 1;
        const segStartIndex = Math.max(groupStart, rowStartIndex);
        const segEndIndex = Math.min(groupEnd, rowEndIndex);
        const startColumn = segStartIndex - rowStartIndex;
        const endColumn = segEndIndex - rowStartIndex;

        if (!segmentsByRow[row]) segmentsByRow[row] = [];
        segmentsByRow[row].push({
          app: grp.app,
          rowIndex: row,
          startColumn: startColumn,
          endColumn: endColumn,
          columnSpan: endColumn - startColumn + 1,
          continuesFromPreviousRow: segStartIndex > groupStart,
          continuesToNextRow: segEndIndex < groupEnd,
          isHighlighted: isHighlighted,
        });
      }
    }

    return segmentsByRow;
  }

  /**
   * 固定グリッド（アイコン型／キャプチャ表示型）の HTML を構築する
   * グルーピング ON 時は 2 枚以上ウィンドウを持つアプリのみ行単位の背面枠でまとめる
   * @param {Array<object>} ordered 表示順に並んだウィンドウ配列
   * @param {"icon" | "capture"} style 表示形式
   * @returns {string} グリッド領域の HTML
   */
  function renderSwitcherGridHtml(ordered, style) {
    const columns = getSwitcherGridColumns(style);
    const groups = state.switcherGrouped ? groupWindowsByApp(state.windows) : [];
    const segmentsByRow = state.switcherGrouped
      ? buildGridGroupSegmentsByRow(groups, columns, state.selectedIndex)
      : Object.create(null);
    const totalRows = Math.ceil(ordered.length / columns);

    let html =
      '<div class="demo-grid-stack is-' +
      style +
      '" style="--grid-cols:' +
      columns +
      ';">';

    for (let rowIndex = 0; rowIndex < totalRows; rowIndex += 1) {
      const start = rowIndex * columns;
      const end = Math.min(start + columns, ordered.length);
      const segments = segmentsByRow[rowIndex] || [];

      html += '<div class="demo-grid-row">';

      // 複数ウィンドウグループの背面コンテナ枠（行またぎ時は開放エッジ表現）
      for (let s = 0; s < segments.length; s += 1) {
        const seg = segments[s];
        const frameClasses = [
          "demo-grid-group-frame",
          seg.isHighlighted ? "is-highlighted" : "",
          seg.continuesFromPreviousRow ? "is-open-leading" : "",
          seg.continuesToNextRow ? "is-open-trailing" : "",
        ]
          .filter(Boolean)
          .join(" ");

        html +=
          '<div class="' +
          frameClasses +
          '" style="--seg-start:' +
          seg.startColumn +
          ";--seg-span:" +
          seg.columnSpan +
          ';" aria-hidden="true"></div>';
      }

      // 前面の固定グリッドアイテム列
      html += '<div class="demo-grid-row-items">';
      for (let i = start; i < end; i += 1) {
        const w = ordered[i];
        const isSel = i === state.selectedIndex;
        const isClosing = state.closingId === w.id;

        if (style === "capture") {
          html +=
            '<button type="button" class="capture-grid-card' +
            (isSel ? " is-selected" : "") +
            '" data-demo-select="' +
            i +
            '">' +
            '<div class="capture-card-thumb-wrap">' +
            renderThumbHtml(w, false) +
            (isClosing ? '<div class="closing-overlay"><span class="closing-spinner"></span></div>' : "") +
            "</div>" +
            '<div class="capture-card-footer">' +
            '<span class="demo-app-badge is-sm ' +
            w.badgeClass +
            '">' +
            escapeHtml(w.code) +
            "</span>" +
            '<div class="capture-card-text">' +
            '<div class="capture-card-app">' +
            escapeHtml(w.app) +
            "</div>" +
            '<div class="capture-card-title">' +
            escapeHtml(w.title) +
            "</div>" +
            "</div>" +
            "</div>" +
            "</button>";
        } else {
          html +=
            '<button type="button" class="demo-icon-tile' +
            (isSel ? " is-selected" : "") +
            '" data-demo-select="' +
            i +
            '">' +
            '<div class="demo-icon-tile-media">' +
            '<span class="demo-app-badge is-xl ' +
            w.badgeClass +
            '">' +
            escapeHtml(w.code) +
            "</span>" +
            (isClosing ? '<div class="closing-overlay"><span class="closing-spinner"></span></div>' : "") +
            "</div>" +
            '<div class="demo-icon-tile-app">' +
            escapeHtml(w.app) +
            "</div>" +
            '<div class="demo-icon-tile-title">' +
            escapeHtml(w.title) +
            "</div>" +
            "</button>";
        }
      }
      html += "</div>";
      html += "</div>";
    }

    html += "</div>";
    return html;
  }

  /**
   * ステージマネージャ型の 1 ウィンドウカード HTML を生成する
   * 3D パース付きサムネイルに左下オーバーレイアプリアイコンとタイトルカプセルを重ねる
   * @param {object} win ウィンドウ情報
   * @param {object} opts 描画オプション
   * @param {number} opts.index 統一選択インデックス
   * @param {string} opts.selectAttr 選択クリック用 data 属性名
   * @param {boolean} opts.isSelected 選択状態かどうか
   * @param {boolean} opts.isClosing 終了スピナー表示中かどうか
   * @param {string} opts.titleHtml エスケープ／ハイライト済みタイトル HTML
   * @param {string} [opts.appHighlightHtml] ランチャー検索一致時に併記するアプリ名 HTML
   * @returns {string} カード要素の HTML
   */
  function renderStageManagerCardHtml(win, opts) {
    const appPrefix = opts.appHighlightHtml
      ? '<span class="sm-title-app">' +
        opts.appHighlightHtml +
        '</span><span class="sm-title-sep" aria-hidden="true">·</span>'
      : "";
    return (
      '<button type="button" class="stage-manager-card' +
      (opts.isSelected ? " is-selected" : "") +
      '" ' +
      opts.selectAttr +
      '="' +
      opts.index +
      '">' +
      '<div class="stage-manager-thumb-shell">' +
      '<div class="stage-manager-thumb-inner">' +
      renderThumbHtml(win, false) +
      (opts.isClosing ? '<div class="closing-overlay"><span class="closing-spinner"></span></div>' : "") +
      "</div>" +
      "</div>" +
      '<div class="sm-overlay-footer">' +
      '<span class="demo-app-badge sm-overlay-badge ' +
      win.badgeClass +
      '">' +
      escapeHtml(win.code) +
      "</span>" +
      '<span class="sm-title-pill">' +
      appPrefix +
      '<span class="sm-title-text">' +
      opts.titleHtml +
      "</span>" +
      "</span>" +
      "</div>" +
      "</button>"
    );
  }

  /**
   * ステージマネージャ型の縦 1 列ウィンドウセクション群 HTML を生成する
   * グルーピング ON 時は 2 枚以上ウィンドウを持つ同一アプリのみ透過背面枠で束ねる
   * @param {Array<object>} windows 表示対象ウィンドウ配列（フラット順）
   * @param {object} opts 描画オプション
   * @param {boolean} opts.grouped グルーピング有効かどうか
   * @param {number} opts.selectedIndex 現在の選択インデックス
   * @param {string} opts.selectAttr 選択クリック用 data 属性名
   * @param {Array<string>} [opts.tokens] 検索ハイライト用トークン配列
   * @param {boolean} [opts.isLauncher] 検索ランチャーモードかどうか
   * @returns {string} セクション群の HTML
   */
  function renderStageManagerWindowSectionsHtml(windows, opts) {
    const tokens = opts.tokens || [];
    const sections = [];

    if (opts.grouped) {
      const groups = groupWindowsByApp(windows);
      let cursor = 0;
      for (let g = 0; g < groups.length; g += 1) {
        const grp = groups[g];
        const items = [];
        for (let i = 0; i < grp.items.length; i += 1) {
          items.push({ index: cursor, win: grp.items[i] });
          cursor += 1;
        }
        sections.push({
          isMultiWindowGroup: items.length >= 2,
          items: items,
        });
      }
    } else {
      for (let i = 0; i < windows.length; i += 1) {
        sections.push({
          isMultiWindowGroup: false,
          items: [{ index: i, win: windows[i] }],
        });
      }
    }

    let html = "";
    for (let s = 0; s < sections.length; s += 1) {
      const sec = sections[s];
      let cardsHtml = "";
      let isGroupHighlighted = false;

      for (let k = 0; k < sec.items.length; k += 1) {
        const item = sec.items[k];
        const w = item.win;
        const isSel = item.index === opts.selectedIndex;
        if (isSel) isGroupHighlighted = true;

        const isClosing = !opts.isLauncher && state.closingId === w.id;
        const appMatches =
          opts.isLauncher && tokens.length > 0 && matchTokens(w.app, tokens) !== null;
        const titleHtml =
          opts.isLauncher && tokens.length > 0 ? highlightText(w.title, tokens) : escapeHtml(w.title);
        const appHighlightHtml = appMatches ? highlightText(w.app, tokens) : "";

        cardsHtml += renderStageManagerCardHtml(w, {
          index: item.index,
          selectAttr: opts.selectAttr,
          isSelected: isSel,
          isClosing: isClosing,
          titleHtml: titleHtml,
          appHighlightHtml: appHighlightHtml,
        });
      }

      if (sec.isMultiWindowGroup) {
        html +=
          '<div class="stage-manager-group' +
          (isGroupHighlighted ? " is-highlighted" : "") +
          '">' +
          cardsHtml +
          "</div>";
      } else {
        html += cardsHtml;
      }
    }

    return html;
  }

  /**
   * ステージマネージャ型 Showcase の右側に表示する作業中デスクトップウィンドウモック HTML を生成する
   * @returns {string} デスクトップ背景ウィンドウの HTML
   */
  function renderStageManagerDesktopMockHtml() {
    return (
      '<div class="stage-manager-desktop-backdrop" aria-hidden="true">' +
      '<div class="sm-feature-desktop-window is-showcase">' +
      '<div class="sm-desktop-win-bar">' +
      '<span class="sm-win-dot is-red"></span>' +
      '<span class="sm-win-dot is-yellow"></span>' +
      '<span class="sm-win-dot is-green"></span>' +
      '<span class="sm-desktop-win-title">Ghostty — ~/dev/Wintch</span>' +
      "</div>" +
      '<div class="sm-desktop-win-body">' +
      '<span class="sm-code-line is-accent" style="width: 54%;"></span>' +
      '<span class="sm-code-line" style="width: 84%;"></span>' +
      '<span class="sm-code-line" style="width: 72%;"></span>' +
      '<span class="sm-code-line" style="width: 78%;"></span>' +
      '<span class="sm-code-line is-muted" style="width: 48%;"></span>' +
      '<span class="sm-code-line" style="width: 64%;"></span>' +
      "</div>" +
      '<div class="sm-desktop-caption">' +
      escapeHtml(t("stageManager.desktopCaption")) +
      "</div>" +
      "</div>" +
      "</div>"
    );
  }

  /**
   * 通常スイッチャー Showcase の HTML を生成する
   * @returns {string} スイッチャー Showcase 領域の HTML
   */
  function renderSwitcherStage() {
    const ordered = getSwitcherOrderedWindows();
    if (state.selectedIndex >= ordered.length) {
      state.selectedIndex = Math.max(0, ordered.length - 1);
    }

    const isStageManager = state.switcherStyle === "stageManager";
    const isWide =
      state.switcherStyle === "capture" || state.switcherStyle === "icon" || isStageManager;
    const isModified = state.windows.length < INITIAL_WINDOWS.length;

    let panelHtml = "";
    if (isStageManager) {
      // ステージマネージャ型（画面左端の透過グラデーション背景＋縦 1 列 3D パースカード）
      const stripContent =
        ordered.length === 0
          ? '<div class="stage-manager-float-empty">' + escapeHtml(t("showcase.emptySwitcher")) + "</div>"
          : '<div class="stage-manager-scroll">' +
            renderStageManagerWindowSectionsHtml(state.windows, {
              grouped: state.switcherGrouped,
              selectedIndex: state.selectedIndex,
              selectAttr: "data-demo-select",
              isLauncher: false,
            }) +
            "</div>";

      panelHtml =
        '<div class="stage-manager-viewport">' +
        '<div class="stage-manager-strip">' +
        stripContent +
        "</div>" +
        renderStageManagerDesktopMockHtml() +
        "</div>";
    } else {
      let panelBody = "";
      if (ordered.length === 0) {
        panelBody = '<div class="launcher-empty">' + escapeHtml(t("showcase.emptySwitcher")) + "</div>";
      } else if (state.switcherStyle === "capture") {
        // キャプチャ表示型（グルーピング ON/OFF いずれも固定カードグリッド、ON 時は複数ウィンドウアプリのみ背面枠表示）
        panelBody = renderSwitcherGridHtml(ordered, "capture");
      } else if (state.switcherStyle === "icon") {
        // アイコン型（グルーピング ON/OFF いずれも固定タイルグリッド、ON 時は複数ウィンドウアプリのみ背面枠表示）
        panelBody = renderSwitcherGridHtml(ordered, "icon");
      } else if (state.switcherGrouped) {
        // リスト型のグルーピング ON（アプリ見出し付き縦型リスト）
        const groups = groupWindowsByApp(state.windows);
        let flatIdx = 0;
        panelBody = '<div class="demo-list">';
        for (let g = 0; g < groups.length; g += 1) {
          if (g > 0) panelBody += '<div class="demo-group-divider"></div>';
          const grp = groups[g];
          panelBody +=
            '<div class="demo-group-header">' +
            '<span class="demo-app-badge is-sm ' +
            grp.badgeClass +
            '">' +
            escapeHtml(grp.code) +
            "</span>" +
            "<span>" +
            escapeHtml(grp.app) +
            "</span>" +
            "</div>";
          for (let i = 0; i < grp.items.length; i += 1) {
            const w = grp.items[i];
            const isSel = flatIdx === state.selectedIndex;
            const isClosing = state.closingId === w.id;
            panelBody +=
              '<button type="button" class="demo-row is-indented' +
              (isSel ? " is-selected" : "") +
              '" data-demo-select="' +
              flatIdx +
              '">' +
              '<span class="demo-row-title" style="opacity:1;">' +
              escapeHtml(w.title) +
              "</span>" +
              (isClosing ? '<span class="closing-spinner" aria-hidden="true"></span>' : "") +
              "</button>";
            flatIdx += 1;
          }
        }
        panelBody += "</div>";
      } else {
        // リスト型のグルーピング OFF（フラット表示）
        panelBody = '<div class="demo-list">';
        for (let i = 0; i < ordered.length; i += 1) {
          const w = ordered[i];
          const isSel = i === state.selectedIndex;
          const isClosing = state.closingId === w.id;
          panelBody +=
            '<button type="button" class="demo-row' +
            (isSel ? " is-selected" : "") +
            '" data-demo-select="' +
            i +
            '">' +
            '<span class="demo-app-badge ' +
            w.badgeClass +
            '">' +
            escapeHtml(w.code) +
            "</span>" +
            '<span class="demo-row-app">' +
            escapeHtml(w.app) +
            "</span>" +
            '<span class="demo-row-title">' +
            escapeHtml(w.title) +
            "</span>" +
            (isClosing ? '<span class="closing-spinner" aria-hidden="true"></span>' : "") +
            "</button>";
        }
        panelBody += "</div>";
      }
      panelHtml = '<div class="wintch-panel">' + panelBody + "</div>";
    }

    return (
      '<div class="panel-column' +
      (isWide ? " is-wide" : "") +
      (isStageManager ? " is-stage-manager" : "") +
      '">' +
      '<div class="stage-toolbar">' +
      '<div class="style-toggle-bar" role="group">' +
      '<button type="button" class="style-toggle-btn' +
      (state.switcherStyle === "list" ? " is-active" : "") +
      '" data-switcher-style="list">' +
      escapeHtml(t("showcase.styleList")) +
      "</button>" +
      '<button type="button" class="style-toggle-btn' +
      (state.switcherStyle === "icon" ? " is-active" : "") +
      '" data-switcher-style="icon">' +
      escapeHtml(t("showcase.styleIcon")) +
      "</button>" +
      '<button type="button" class="style-toggle-btn' +
      (state.switcherStyle === "capture" ? " is-active" : "") +
      '" data-switcher-style="capture">' +
      escapeHtml(t("showcase.styleCapture")) +
      "</button>" +
      '<button type="button" class="style-toggle-btn' +
      (isStageManager ? " is-active" : "") +
      '" data-switcher-style="stageManager">' +
      escapeHtml(t("showcase.styleStageManager")) +
      "</button>" +
      "</div>" +
      '<button type="button" class="group-toggle-btn' +
      (state.switcherGrouped ? " is-on" : "") +
      '" data-switcher-group-toggle>' +
      '<span class="group-toggle-dot" aria-hidden="true"></span>' +
      "<span>" +
      escapeHtml(t("showcase.groupByApp")) +
      "</span>" +
      "</button>" +
      "</div>" +
      panelHtml +
      '<div class="demo-controls">' +
      '<button type="button" class="demo-control-btn" data-demo-action="prev"' +
      (ordered.length <= 1 ? " disabled" : "") +
      ">" +
      escapeHtml(t("showcase.prev")) +
      " <kbd>⌥⇧⇥</kbd></button>" +
      '<button type="button" class="demo-control-btn" data-demo-action="next"' +
      (ordered.length <= 1 ? " disabled" : "") +
      ">" +
      escapeHtml(t("showcase.next")) +
      " <kbd>⌥⇥</kbd></button>" +
      '<button type="button" class="demo-control-btn is-danger" data-demo-action="close"' +
      (ordered.length === 0 || state.closingId ? " disabled" : "") +
      ">" +
      escapeHtml(t("showcase.close")) +
      " <kbd>⌥Q</kbd></button>" +
      (isModified
        ? '<button type="button" class="demo-control-btn" data-demo-action="reset">' +
          escapeHtml(t("showcase.reset")) +
          "</button>"
        : "") +
      "</div>" +
      "</div>"
    );
  }

  function renderLauncherStage() {
    const rawQuery = state.launcherQuery || "";
    const tokens = rawQuery
      .trim()
      .toLowerCase()
      .split(/\s+/)
      .filter(Boolean);

    // ウィンドウ候補をファジー検索
    const matchedWindows =
      tokens.length === 0
        ? state.windows.slice()
        : state.windows.filter(function (w) {
            return matchTokens(w.app + " " + w.title, tokens) !== null;
          });

    // 上部に出現したアプリを除外したアプリ起動候補（検索入力時のみ表示）
    const shownApps = new Set(
      matchedWindows.map(function (w) {
        return w.app.toLowerCase();
      })
    );
    const matchedApps =
      tokens.length === 0
        ? []
        : LAUNCHABLE_APPS.filter(function (app) {
            const locName = app.names[state.locale] || app.names.en;
            if (shownApps.has(app.alias.toLowerCase()) || shownApps.has(locName.toLowerCase())) {
              return false;
            }
            return matchTokens(locName + " " + app.alias, tokens) !== null;
          });

    const totalCount = matchedWindows.length + matchedApps.length;
    if (state.launcherSelectedIndex >= totalCount) {
      state.launcherSelectedIndex = 0;
    }

    const isStageManager = state.launcherStyle === "stageManager";
    let panelHtml = "";

    if (isStageManager) {
      // ステージマネージャ型検索ランチャー（左端透過グラデーション上に独立フロート検索バー＋3D カード＋起動候補）
      const searchBarHtml =
        '<div class="stage-manager-float-search">' +
        '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="11" cy="11" r="8"/><path d="m21 21-4.34-4.34"/></svg>' +
        '<input id="demo-launcher-input" type="text" class="launcher-input" value="' +
        escapeHtml(rawQuery) +
        '" placeholder="' +
        escapeHtml(t("showcase.searchPlaceholder")) +
        '" aria-label="' +
        escapeHtml(t("showcase.searchPlaceholder")) +
        '" />' +
        (rawQuery
          ? '<button type="button" class="launcher-clear-btn" data-sample-query="" aria-label="Clear">×</button>'
          : "") +
        "</div>";

      let bodyHtml = "";
      if (totalCount === 0) {
        bodyHtml =
          '<div class="stage-manager-float-empty">' + escapeHtml(t("showcase.noMatches")) + "</div>";
      } else {
        bodyHtml = '<div class="stage-manager-scroll">';
        if (matchedWindows.length > 0) {
          bodyHtml += renderStageManagerWindowSectionsHtml(matchedWindows, {
            grouped: state.launcherGrouped,
            selectedIndex: state.launcherSelectedIndex,
            selectAttr: "data-launcher-select",
            tokens: tokens,
            isLauncher: true,
          });
        }
        if (matchedApps.length > 0) {
          const secLabel =
            matchedWindows.length > 0
              ? t("showcase.launchSection")
              : t("showcase.launchEmptyWindowsSection");
          bodyHtml +=
            '<div class="stage-manager-launch-box">' +
            '<div class="launcher-section-label">' +
            escapeHtml(secLabel) +
            "</div>";
          let appIdx = matchedWindows.length;
          for (let i = 0; i < matchedApps.length; i += 1) {
            const app = matchedApps[i];
            const locName = app.names[state.locale] || app.names.en;
            const showAlias = locName.toLowerCase() !== app.alias.toLowerCase();
            const isSel = appIdx === state.launcherSelectedIndex;
            bodyHtml +=
              '<button type="button" class="demo-row is-compact' +
              (isSel ? " is-selected" : "") +
              '" data-launcher-select="' +
              appIdx +
              '">' +
              '<span class="demo-app-badge is-sm ' +
              app.badgeClass +
              '">' +
              escapeHtml(app.code) +
              "</span>" +
              '<span class="demo-row-app">' +
              highlightText(locName, tokens) +
              "</span>" +
              (showAlias
                ? '<span class="demo-row-title">' + highlightText(app.alias, tokens) + "</span>"
                : '<span class="demo-row-title"></span>') +
              '<span class="demo-row-badge">' +
              escapeHtml(t("showcase.launchBadge")) +
              "</span>" +
              "</button>";
            appIdx += 1;
          }
          bodyHtml += "</div>";
        }
        bodyHtml += "</div>";
      }

      panelHtml =
        '<div class="stage-manager-viewport">' +
        '<div class="stage-manager-strip is-launcher">' +
        searchBarHtml +
        bodyHtml +
        "</div>" +
        renderStageManagerDesktopMockHtml() +
        "</div>";
    } else {
      let listHtml = "";
      if (totalCount === 0) {
        listHtml = '<div class="launcher-empty">' + escapeHtml(t("showcase.noMatches")) + "</div>";
      } else {
        let itemIndex = 0;
        listHtml = '<div class="demo-list">';

        if (matchedWindows.length > 0) {
          if (state.launcherGrouped) {
            const groups = groupWindowsByApp(matchedWindows);
            for (let g = 0; g < groups.length; g += 1) {
              if (g > 0) listHtml += '<div class="demo-group-divider"></div>';
              const grp = groups[g];
              listHtml +=
                '<div class="demo-group-header">' +
                '<span class="demo-app-badge is-sm ' +
                grp.badgeClass +
                '">' +
                escapeHtml(grp.code) +
                "</span>" +
                "<span>" +
                highlightText(grp.app, tokens) +
                "</span>" +
                "</div>";
              for (let i = 0; i < grp.items.length; i += 1) {
                const w = grp.items[i];
                const isSel = itemIndex === state.launcherSelectedIndex;
                listHtml +=
                  '<button type="button" class="demo-row is-indented' +
                  (isSel ? " is-selected" : "") +
                  '" data-launcher-select="' +
                  itemIndex +
                  '">' +
                  (state.launcherStyle === "capture" ? renderThumbHtml(w, true) : "") +
                  '<span class="demo-row-title" style="opacity:1;">' +
                  highlightText(w.title, tokens) +
                  "</span>" +
                  "</button>";
                itemIndex += 1;
              }
            }
          } else {
            for (let i = 0; i < matchedWindows.length; i += 1) {
              const w = matchedWindows[i];
              const isSel = itemIndex === state.launcherSelectedIndex;
              listHtml +=
                '<button type="button" class="demo-row' +
                (isSel ? " is-selected" : "") +
                '" data-launcher-select="' +
                itemIndex +
                '">' +
                (state.launcherStyle === "capture" ? renderThumbHtml(w, true) : "") +
                '<span class="demo-app-badge ' +
                w.badgeClass +
                '">' +
                escapeHtml(w.code) +
                "</span>" +
                '<span class="demo-row-app">' +
                highlightText(w.app, tokens) +
                "</span>" +
                '<span class="demo-row-title">' +
                highlightText(w.title, tokens) +
                "</span>" +
                "</button>";
              itemIndex += 1;
            }
          }
        }

        if (matchedApps.length > 0) {
          if (matchedWindows.length > 0) {
            listHtml += '<div class="demo-group-divider"></div>';
          }
          const secLabel =
            matchedWindows.length > 0
              ? t("showcase.launchSection")
              : t("showcase.launchEmptyWindowsSection");
          listHtml += '<div class="launcher-section-label">' + escapeHtml(secLabel) + "</div>";

          for (let i = 0; i < matchedApps.length; i += 1) {
            const app = matchedApps[i];
            const locName = app.names[state.locale] || app.names.en;
            const showAlias = locName.toLowerCase() !== app.alias.toLowerCase();
            const isSel = itemIndex === state.launcherSelectedIndex;
            listHtml +=
              '<button type="button" class="demo-row' +
              (isSel ? " is-selected" : "") +
              '" data-launcher-select="' +
              itemIndex +
              '">' +
              '<span class="demo-app-badge ' +
              app.badgeClass +
              '">' +
              escapeHtml(app.code) +
              "</span>" +
              '<span class="demo-row-app">' +
              highlightText(locName, tokens) +
              "</span>" +
              '<span class="demo-row-title">' +
              (showAlias ? highlightText(app.alias, tokens) : "") +
              "</span>" +
              '<span class="demo-row-badge">' +
              escapeHtml(t("showcase.launchBadge")) +
              "</span>" +
              "</button>";
            itemIndex += 1;
          }
        }
        listHtml += "</div>";
      }

      panelHtml =
        '<div class="wintch-panel">' +
        '<div class="launcher-input-bar">' +
        '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="11" cy="11" r="8"/><path d="m21 21-4.34-4.34"/></svg>' +
        '<input id="demo-launcher-input" type="text" class="launcher-input" value="' +
        escapeHtml(rawQuery) +
        '" placeholder="' +
        escapeHtml(t("showcase.searchPlaceholder")) +
        '" aria-label="' +
        escapeHtml(t("showcase.searchPlaceholder")) +
        '" />' +
        (rawQuery
          ? '<button type="button" class="launcher-clear-btn" data-sample-query="" aria-label="Clear">×</button>'
          : "") +
        "</div>" +
        listHtml +
        "</div>";
    }

    return (
      '<div class="panel-column' +
      (isStageManager ? " is-wide is-stage-manager" : "") +
      '">' +
      '<div class="stage-toolbar">' +
      '<div class="style-toggle-bar" role="group">' +
      '<button type="button" class="style-toggle-btn' +
      (state.launcherStyle === "list" ? " is-active" : "") +
      '" data-launcher-style="list">' +
      escapeHtml(t("showcase.styleList")) +
      "</button>" +
      '<button type="button" class="style-toggle-btn' +
      (state.launcherStyle === "capture" ? " is-active" : "") +
      '" data-launcher-style="capture">' +
      escapeHtml(t("showcase.styleCapture")) +
      "</button>" +
      '<button type="button" class="style-toggle-btn' +
      (isStageManager ? " is-active" : "") +
      '" data-launcher-style="stageManager">' +
      escapeHtml(t("showcase.styleStageManager")) +
      "</button>" +
      "</div>" +
      '<button type="button" class="group-toggle-btn' +
      (state.launcherGrouped ? " is-on" : "") +
      '" data-launcher-group-toggle>' +
      '<span class="group-toggle-dot" aria-hidden="true"></span>' +
      "<span>" +
      escapeHtml(t("showcase.groupByApp")) +
      "</span>" +
      "</button>" +
      "</div>" +
      panelHtml +
      '<div class="demo-controls">' +
      '<span style="color:rgba(248,250,252,0.78);font-size:0.75rem;font-weight:600;">' +
      escapeHtml(t("showcase.sampleLabel")) +
      "</span>" +
      '<button type="button" class="demo-control-btn" data-sample-query="note">note</button>' +
      '<button type="button" class="demo-control-btn" data-sample-query="safari">safari</button>' +
      '<button type="button" class="demo-control-btn" data-sample-query="calc">calc</button>' +
      '<button type="button" class="demo-control-btn" data-sample-query="">All</button>' +
      "</div>" +
      "</div>"
    );
  }

  function renderSettingsStage() {
    let paneHtml = "";
    if (state.settingsTab === "general") {
      paneHtml =
        '<div class="settings-group">' +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sLaunchAtLogin")) +
        '</div><span class="settings-pill-val is-granted">' +
        escapeHtml(t("showcase.sOn")) +
        "</span></div>" +
        '<div class="settings-row"><div><div class="settings-row-label">' +
        escapeHtml(t("showcase.sAutoUpdate")) +
        '</div><div class="settings-row-sub">' +
        escapeHtml(t("showcase.sAutoUpdateSub")) +
        '</div></div><span class="settings-pill-val">' +
        escapeHtml(t("showcase.sOff")) +
        "</span></div>" +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sLanguage")) +
        '</div><span class="settings-pill-val">' +
        escapeHtml(t("showcase.sLanguageValue")) +
        "</span></div>" +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sTitleTruncation")) +
        '</div><span class="settings-pill-val">' +
        escapeHtml(t("showcase.sTitleTruncationValue")) +
        "</span></div>" +
        "</div>";
    } else if (state.settingsTab === "switcher") {
      paneHtml =
        '<div class="settings-group">' +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sShortcut")) +
        '</div><span class="settings-pill-val">⌥ + Tab</span></div>' +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sDisplayStyle")) +
        '</div><span class="settings-pill-val">' +
        escapeHtml(t("showcase.sStyleList")) +
        "</span></div>" +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sGroupByApp")) +
        '</div><span class="settings-pill-val is-granted">' +
        escapeHtml(t("showcase.sOn")) +
        "</span></div>" +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sDragTabSwitcher")) +
        '</div><span class="settings-pill-val is-granted">' +
        escapeHtml(t("showcase.sOn")) +
        "</span></div>" +
        "</div>";
    } else if (state.settingsTab === "launcher") {
      paneHtml =
        '<div class="settings-group">' +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sShortcut")) +
        '</div><span class="settings-pill-val">⌥ + Space</span></div>' +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sDisplayStyle")) +
        '</div><span class="settings-pill-val">' +
        escapeHtml(t("showcase.sStyleLauncher")) +
        "</span></div>" +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sGroupByApp")) +
        '</div><span class="settings-pill-val is-granted">' +
        escapeHtml(t("showcase.sOn")) +
        "</span></div>" +
        "</div>";
    } else {
      paneHtml =
        '<div class="settings-group">' +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sAccessibility")) +
        '</div><span class="settings-pill-val is-granted">' +
        escapeHtml(t("showcase.sGranted")) +
        "</span></div>" +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sScreenRecording")) +
        '</div><span class="settings-pill-val is-optin">' +
        escapeHtml(t("showcase.sOptInOnly")) +
        "</span></div>" +
        "</div>" +
        '<div class="settings-group">' +
        '<div class="settings-row"><div class="settings-row-label">Wintch · ' +
        escapeHtml(t("showcase.sAppInfo")) +
        '</div><span class="settings-pill-val">' +
        escapeHtml(state.releaseVersion) +
        "</span></div>" +
        '<div class="settings-row"><div class="settings-row-label">' +
        escapeHtml(t("showcase.sCheckUpdates")) +
        '</div><span class="settings-pill-val is-optin">GitHub Releases</span></div>' +
        "</div>";
    }

    return (
      '<div class="panel-column is-wide">' +
      '<div class="wintch-panel">' +
      '<div class="settings-mock">' +
      '<div class="settings-sidebar" role="tablist">' +
      renderSettingsNavBtn("general", t("showcase.settingsGeneral")) +
      renderSettingsNavBtn("switcher", t("showcase.settingsSwitcher")) +
      renderSettingsNavBtn("launcher", t("showcase.settingsLauncher")) +
      renderSettingsNavBtn("system", t("showcase.settingsSystem")) +
      "</div>" +
      '<div class="settings-pane">' +
      paneHtml +
      "</div>" +
      "</div>" +
      "</div>" +
      "</div>"
    );
  }

  function renderSettingsNavBtn(id, label) {
    const active = state.settingsTab === id ? " is-active" : "";
    return (
      '<button type="button" class="settings-nav-btn' +
      active +
      '" data-settings-tab="' +
      id +
      '">' +
      escapeHtml(label) +
      "</button>"
    );
  }

  function bindLauncherInputEvents(stage) {
    const input = stage.querySelector("#demo-launcher-input");
    if (!input) return;
    input.addEventListener("input", function () {
      const caretPos = input.selectionStart;
      state.launcherQuery = input.value;
      state.launcherSelectedIndex = 0;
      renderShowcase();
      const refreshed = document.getElementById("demo-launcher-input");
      if (refreshed) {
        refreshed.focus();
        if (typeof caretPos === "number") {
          refreshed.setSelectionRange(caretPos, caretPos);
        }
      }
    });
  }

  /* ========================================================================
     5. イベント委譲・初期化
     ======================================================================== */

  function bindEvents() {
    // テーマ切替（system -> light -> dark -> system）
    const themeBtn = document.getElementById("theme-toggle");
    if (themeBtn) {
      themeBtn.addEventListener("click", function () {
        const order = ["system", "light", "dark"];
        const next = order[(order.indexOf(state.themeChoice) + 1) % order.length];
        applyTheme(next);
      });
    }

    // OS テーマ変更追従（system 選択時）
    if (window.matchMedia) {
      const mq = window.matchMedia("(prefers-color-scheme: dark)");
      const onThemeChange = function () {
        if (state.themeChoice === "system") applyTheme("system");
      };
      if (mq.addEventListener) {
        mq.addEventListener("change", onThemeChange);
      } else if (mq.addListener) {
        mq.addListener(onThemeChange);
      }
    }

    // 言語ドロップダウン
    const localeTrigger = document.getElementById("locale-trigger");
    const localeMenu = document.getElementById("locale-menu");
    if (localeTrigger && localeMenu) {
      const closeLocaleMenu = function () {
        localeMenu.hidden = true;
        localeTrigger.setAttribute("aria-expanded", "false");
      };
      localeTrigger.addEventListener("click", function (e) {
        e.stopPropagation();
        const isOpen = !localeMenu.hidden;
        localeMenu.hidden = isOpen;
        localeTrigger.setAttribute("aria-expanded", isOpen ? "false" : "true");
      });
      localeMenu.addEventListener("click", function (e) {
        const opt = e.target.closest(".locale-option[data-locale]");
        if (!opt) return;
        applyLocale(opt.getAttribute("data-locale"), true);
        closeLocaleMenu();
      });
      document.addEventListener("click", function (e) {
        if (!localeMenu.hidden && !localeTrigger.contains(e.target) && !localeMenu.contains(e.target)) {
          closeLocaleMenu();
        }
      });
      document.addEventListener("keydown", function (e) {
        if (e.key === "Escape" && !localeMenu.hidden) {
          closeLocaleMenu();
          localeTrigger.focus();
        }
      });
    }

    // コマンドコピーボタン
    document.addEventListener("click", function (e) {
      const copyBtn = e.target.closest("[data-copy]");
      if (copyBtn) {
        handleCopyClick(copyBtn);
        return;
      }

      // Showcase 上部タブ切替
      const tabBtn = e.target.closest("[data-showcase-tab]");
      if (tabBtn) {
        const nextTab = tabBtn.getAttribute("data-showcase-tab");
        if (nextTab && nextTab !== state.activeTab) {
          state.activeTab = nextTab;
          const allTabs = document.querySelectorAll("[data-showcase-tab]");
          for (let i = 0; i < allTabs.length; i += 1) {
            const active = allTabs[i] === tabBtn;
            allTabs[i].classList.toggle("is-active", active);
            allTabs[i].setAttribute("aria-selected", active ? "true" : "false");
          }
          renderShowcase();
        }
        return;
      }

      // 通常スイッチャー表示形式切替
      const styleBtn = e.target.closest("[data-switcher-style]");
      if (styleBtn) {
        state.switcherStyle = styleBtn.getAttribute("data-switcher-style");
        renderShowcase();
        return;
      }

      // 通常スイッチャーグルーピング切替（選択中のウィンドウを維持して再配置する）
      if (e.target.closest("[data-switcher-group-toggle]")) {
        const beforeOrdered = getSwitcherOrderedWindows();
        const selectedWin = beforeOrdered[state.selectedIndex];
        state.switcherGrouped = !state.switcherGrouped;
        if (selectedWin) {
          const afterOrdered = getSwitcherOrderedWindows();
          const nextIdx = afterOrdered.findIndex(function (w) {
            return w.id === selectedWin.id;
          });
          if (nextIdx !== -1) state.selectedIndex = nextIdx;
        }
        renderShowcase();
        return;
      }

      // 通常スイッチャー項目クリック選択
      const demoSel = e.target.closest("[data-demo-select]");
      if (demoSel) {
        state.selectedIndex = Number(demoSel.getAttribute("data-demo-select")) || 0;
        renderShowcase();
        return;
      }

      // 通常スイッチャー操作ボタン（前へ・次へ・閉じる・リセット）
      const actionBtn = e.target.closest("[data-demo-action]");
      if (actionBtn) {
        const action = actionBtn.getAttribute("data-demo-action");
        const ordered = getSwitcherOrderedWindows();
        if (action === "prev" && ordered.length > 0) {
          state.selectedIndex = (state.selectedIndex - 1 + ordered.length) % ordered.length;
          renderShowcase();
        } else if (action === "next" && ordered.length > 0) {
          state.selectedIndex = (state.selectedIndex + 1) % ordered.length;
          renderShowcase();
        } else if (action === "close" && ordered.length > 0 && !state.closingId) {
          const target = ordered[state.selectedIndex];
          if (!target) return;
          // 終了処理中スピナーを短時間表示してから一覧から除外する
          state.closingId = target.id;
          renderShowcase();
          window.setTimeout(function () {
            state.windows = state.windows.filter(function (w) {
              return w.id !== target.id;
            });
            state.closingId = null;
            const remaining = getSwitcherOrderedWindows();
            if (state.selectedIndex >= remaining.length) {
              state.selectedIndex = Math.max(0, remaining.length - 1);
            }
            renderShowcase();
          }, 420);
        } else if (action === "reset") {
          state.windows = INITIAL_WINDOWS.map(cloneObject);
          state.selectedIndex = 1;
          state.closingId = null;
          renderShowcase();
        }
        return;
      }

      // 検索ランチャー表示形式・グルーピング・選択・サンプルクエリ
      const lStyle = e.target.closest("[data-launcher-style]");
      if (lStyle) {
        state.launcherStyle = lStyle.getAttribute("data-launcher-style");
        renderShowcase();
        return;
      }
      if (e.target.closest("[data-launcher-group-toggle]")) {
        state.launcherGrouped = !state.launcherGrouped;
        renderShowcase();
        return;
      }
      const lSel = e.target.closest("[data-launcher-select]");
      if (lSel) {
        state.launcherSelectedIndex = Number(lSel.getAttribute("data-launcher-select")) || 0;
        renderShowcase();
        return;
      }
      const sampleBtn = e.target.closest("[data-sample-query]");
      if (sampleBtn) {
        state.launcherQuery = sampleBtn.getAttribute("data-sample-query") || "";
        state.launcherSelectedIndex = 0;
        renderShowcase();
        return;
      }

      // 設定画面サイドバー切替
      const sTab = e.target.closest("[data-settings-tab]");
      if (sTab) {
        state.settingsTab = sTab.getAttribute("data-settings-tab") || "general";
        renderShowcase();
      }
    });

    // ビューポート幅変更でグリッド列数が切り替わった場合に再描画し、行またぎ背面枠を追従させる
    let lastIconCols = getSwitcherGridColumns("icon");
    let lastCaptureCols = getSwitcherGridColumns("capture");
    window.addEventListener("resize", function () {
      const nextIconCols = getSwitcherGridColumns("icon");
      const nextCaptureCols = getSwitcherGridColumns("capture");
      if (nextIconCols === lastIconCols && nextCaptureCols === lastCaptureCols) return;
      lastIconCols = nextIconCols;
      lastCaptureCols = nextCaptureCols;
      if (
        state.activeTab === "switcher" &&
        (state.switcherStyle === "icon" || state.switcherStyle === "capture")
      ) {
        renderShowcase();
      }
    });
  }

  function init() {
    applyTheme(state.themeChoice);
    bindEvents();
    applyLocale(state.locale, false);
    fetchLatestRelease();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
