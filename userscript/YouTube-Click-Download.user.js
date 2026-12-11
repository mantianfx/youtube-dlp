// ==UserScript==
// @name         YouTube 点击下载
// @namespace    io.github.mantianfx.youtube-dlp
// @version      1.0.1
// @description  在 YouTube 播放器左上角添加下载按钮，交给本机 yt-dlp 下载桥处理。
// @homepageURL  https://github.com/mantianfx/youtube-dlp
// @supportURL   https://github.com/mantianfx/youtube-dlp/issues
// @downloadURL  https://raw.githubusercontent.com/mantianfx/youtube-dlp/main/userscript/YouTube-Click-Download.user.js
// @updateURL    https://raw.githubusercontent.com/mantianfx/youtube-dlp/main/userscript/YouTube-Click-Download.user.js
// @author       mantianfx
// @match        https://www.youtube.com/*
// @match        https://youtube.com/*
// @match        https://m.youtube.com/*
// @grant        GM_addStyle
// @run-at       document-idle
// @noframes
// ==/UserScript==

(() => {
  "use strict";

  const BRIDGE_TOKEN = "7d3fab38e0ae4449b770ae7f73926899";
  const BUTTON_CLASS = "ytcd-button";
  const HOST_ATTR = "data-ytcd-host";
  const ICON_DOWNLOAD = `
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path d="M12 3v11m0 0 4-4m-4 4-4-4M5 19h14"/>
    </svg>`;
  const ICON_DONE = `
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path d="m5 12 4 4L19 6"/>
    </svg>`;
  const ICON_ERROR = `
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path d="M12 5v9m0 4v.01"/>
    </svg>`;

  let scanTimer = 0;
  let resetTimer = 0;

  GM_addStyle(`
    .${BUTTON_CLASS} {
      position: absolute;
      top: 0.5em;
      left: 0.5em;
      z-index: 2147483647;
      display: grid;
      place-items: center;
      box-sizing: border-box;
      width: 33px;
      height: 33px;
      margin: 0;
      padding: 0;
      border: 2px solid rgba(255, 255, 255, 0.96);
      border-radius: 6px;
      background: #e0245e;
      color: #fff;
      box-shadow: 0 2px 8px rgba(0, 0, 0, 0.4);
      opacity: 0;
      pointer-events: none;
      cursor: pointer;
      transform: translateY(-2px);
      transition: opacity 140ms ease, transform 140ms ease, background 140ms ease;
    }

    [${HOST_ATTR}]:hover > .${BUTTON_CLASS},
    .${BUTTON_CLASS}[data-state="busy"],
    .${BUTTON_CLASS}[data-state="done"],
    .${BUTTON_CLASS}[data-state="error"] {
      opacity: 1;
      pointer-events: auto;
    }

    [${HOST_ATTR}]:hover > .${BUTTON_CLASS} {
      transform: translateY(0);
    }

    .${BUTTON_CLASS}:hover {
      background: #f23168;
      transform: translateY(0) scale(1.04);
    }

    .${BUTTON_CLASS}:active {
      transform: translateY(0) scale(0.96);
    }

    .${BUTTON_CLASS}[data-state="done"] {
      background: #2e9b57;
    }

    .${BUTTON_CLASS}[data-state="error"] {
      background: #fff;
      color: #d7263d;
    }

    .${BUTTON_CLASS} svg {
      width: 19px;
      height: 19px;
      fill: none;
      stroke: currentColor;
      stroke-width: 2.4;
      stroke-linecap: round;
      stroke-linejoin: round;
      pointer-events: none;
    }

    .${BUTTON_CLASS}[data-state="busy"]::after {
      content: "";
      width: 14px;
      height: 14px;
      border: 2px solid rgba(255, 255, 255, 0.42);
      border-top-color: #fff;
      border-radius: 50%;
      animation: ytcd-spin 0.75s linear infinite;
    }

    .${BUTTON_CLASS}[data-state="busy"] svg {
      display: none;
    }

    @media (hover: none) {
      .${BUTTON_CLASS} {
        opacity: 0.85;
        pointer-events: auto;
      }
    }

    @keyframes ytcd-spin {
      to { transform: rotate(360deg); }
    }
  `);

  function currentVideoId() {
    const path = location.pathname;
    if (path === "/watch" || path === "/watch/") {
      return new URL(location.href).searchParams.get("v");
    }

    const shortsMatch = path.match(/^\/shorts\/([A-Za-z0-9_-]+)/);
    if (shortsMatch) return shortsMatch[1];

    const liveMatch = path.match(/^\/live\/([A-Za-z0-9_-]+)/);
    return liveMatch ? liveMatch[1] : null;
  }

  function findPlayer() {
    return document.querySelector("#movie_player, #shorts-player");
  }

  function setButtonState(button, state, title) {
    clearTimeout(resetTimer);
    button.dataset.state = state;
    button.innerHTML = state === "busy" ? "" : state === "done" ? ICON_DONE : state === "error" ? ICON_ERROR : ICON_DOWNLOAD;
    button.title = title;
    button.setAttribute("aria-label", title);

    if (state === "done" || state === "error") {
      resetTimer = window.setTimeout(() => {
        setButtonState(button, "idle", "下载到“下载”文件夹（需要已安装配套下载桥）");
      }, 2200);
    }
  }

  function createButton() {
    const button = document.createElement("button");
    button.type = "button";
    button.className = BUTTON_CLASS;
    button.dataset.state = "idle";
    setButtonState(button, "idle", "下载到“下载”文件夹（需要已安装配套下载桥）");

    button.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();

      const videoId = currentVideoId();
      if (!videoId) {
        setButtonState(button, "error", "当前页面不是可下载的 YouTube 视频");
        return;
      }

      const canonicalURL = `https://www.youtube.com/watch?v=${encodeURIComponent(videoId)}`;
      const bridgeURL = `ytclick://download?key=${encodeURIComponent(BRIDGE_TOKEN)}&url=${encodeURIComponent(canonicalURL)}`;

      setButtonState(button, "busy", "正在唤起下载桥…");

      const bridgeLink = document.createElement("a");
      bridgeLink.href = bridgeURL;
      bridgeLink.hidden = true;
      document.documentElement.appendChild(bridgeLink);
      bridgeLink.click();
      bridgeLink.remove();

      window.setTimeout(() => {
        setButtonState(button, "done", "已交给下载桥；完成后会在 Finder 中显示文件");
      }, 550);
    }, { passive: false });

    return button;
  }

  function attachButton() {
    scanTimer = 0;
    if (!currentVideoId()) return;

    const player = findPlayer();
    if (!player) return;

    for (const oldButton of document.querySelectorAll(`.${BUTTON_CLASS}`)) {
      if (oldButton.parentElement !== player) oldButton.remove();
    }

    player.setAttribute(HOST_ATTR, "true");
    if (!player.querySelector(`:scope > .${BUTTON_CLASS}`)) {
      player.appendChild(createButton());
    }
  }

  function scheduleScan() {
    if (scanTimer) return;
    scanTimer = window.setTimeout(attachButton, 180);
  }

  scheduleScan();
  new MutationObserver(scheduleScan).observe(document.documentElement, {
    childList: true,
    subtree: true
  });

  window.addEventListener("yt-navigate-finish", scheduleScan, { passive: true });
  window.addEventListener("popstate", scheduleScan, { passive: true });
})();
