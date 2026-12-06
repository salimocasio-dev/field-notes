(function () {
  'use strict';

  var VALID_PLAYER_ID = /^[A-Za-z0-9_-]{1,128}$/;

  var ALLOWED_HOSTS = {
    'https://www.youtube-nocookie.com': true,
    'https://www.youtube.com': true
  };

  var ALLOWED_POINTER_EVENTS = {
    auto: true,
    initial: true,
    none: true
  };

  var ALLOWED_PLAYER_VAR_KEYS = [
    'autoplay',
    'mute',
    'cc_lang_pref',
    'cc_load_policy',
    'color',
    'controls',
    'disablekb',
    'enablejsapi',
    'fs',
    'hl',
    'iv_load_policy',
    'loop',
    'playsinline',
    'rel',
    'start',
    'end',
    'list',
    'listType'
  ];

  var ALLOWED_PLAYER_METHODS = {
    cuePlaylist: true,
    cueVideoById: true,
    cueVideoByUrl: true,
    getCurrentTime: true,
    getDuration: true,
    getPlaybackRate: true,
    getPlayerState: true,
    getPlaylistIndex: true,
    getVideoEmbedCode: true,
    getVideoLoadedFraction: true,
    getVideoUrl: true,
    getVolume: true,
    isMuted: true,
    loadPlaylist: true,
    loadVideoById: true,
    loadVideoByUrl: true,
    mute: true,
    nextVideo: true,
    pauseVideo: true,
    playVideo: true,
    playVideoAt: true,
    previousVideo: true,
    seekTo: true,
    setLoop: true,
    setPlaybackRate: true,
    setShuffle: true,
    setSize: true,
    setVolume: true,
    stopVideo: true,
    unMute: true
  };

  var searchParams = new URLSearchParams(window.location.search);

  var rawPlayerId = searchParams.get('playerId');
  var playerId = rawPlayerId === null || rawPlayerId === '' ? 'player' : rawPlayerId;
  if (!VALID_PLAYER_ID.test(playerId)) {
    return;
  }

  var rawHost = searchParams.get('host');
  var host =
    rawHost === null || rawHost === ''
      ? 'https://www.youtube-nocookie.com'
      : rawHost;
  if (!Object.prototype.hasOwnProperty.call(ALLOWED_HOSTS, host)) {
    return;
  }

  var rawPointerEvents = searchParams.get('pointerEvents');
  var pointerEvents =
    rawPointerEvents &&
    Object.prototype.hasOwnProperty.call(ALLOWED_POINTER_EVENTS, rawPointerEvents)
      ? rawPointerEvents
      : 'initial';

  var rawInterval = searchParams.get('videoStateUpdateInterval');
  var parsedInterval = rawInterval !== null ? parseInt(rawInterval, 10) : NaN;
  var videoStateUpdateInterval =
    isFinite(parsedInterval) && parsedInterval > 0
      ? Math.min(10000, Math.max(50, parsedInterval))
      : 100;

  var playerVars = {};
  var rawPlayerVars = searchParams.get('playerVars');
  if (rawPlayerVars) {
    try {
      var parsedVars = JSON.parse(rawPlayerVars);
      if (
        parsedVars !== null &&
        typeof parsedVars === 'object' &&
        !Array.isArray(parsedVars)
      ) {
        for (var i = 0; i < ALLOWED_PLAYER_VAR_KEYS.length; i++) {
          var varKey = ALLOWED_PLAYER_VAR_KEYS[i];
          if (Object.prototype.hasOwnProperty.call(parsedVars, varKey)) {
            var varVal = parsedVars[varKey];
            if (
              typeof varVal === 'string' ||
              typeof varVal === 'number' ||
              typeof varVal === 'boolean'
            ) {
              playerVars[varKey] = varVal;
            }
          }
        }
      }
    } catch (_) {
      // Ignore malformed playerVars JSON and fall back to defaults.
    }
  }

  playerVars.enablejsapi = 1;
  if (window.location && window.location.origin && window.location.origin !== 'null') {
    playerVars.origin = window.location.origin;
    playerVars.widget_referrer = window.location.origin;
  }

  var mount = document.getElementById('player-mount');
  if (!mount) {
    return;
  }

  document.documentElement.setAttribute('data-pointer-events', pointerEvents);
  mount.id = playerId;

  var player;
  var timerId;

  function stopVideoStateTimer() {
    if (timerId !== undefined) {
      clearInterval(timerId);
      timerId = undefined;
    }
  }

  function sendMessage(key, data) {
    var targetOrigin = window.location && window.location.origin;
    if (
      !window.parent ||
      window.parent === window ||
      !targetOrigin ||
      targetOrigin === 'null'
    ) {
      return;
    }
    var message = { playerId: playerId };
    message[key] = data;
    window.parent.postMessage(JSON.stringify(message), targetOrigin);
  }

  var ALLOWED_GLOBAL_FUNCTIONS = {
    getVideoData: function () {
      return JSON.stringify(player.getVideoData());
    },
    getPlaylist: function () {
      return JSON.stringify(player.getPlaylist());
    },
    getAvailablePlaybackRates: function () {
      return JSON.stringify(player.getAvailablePlaybackRates());
    }
  };

  function safeCall(rawFunction) {
    if (!player) {
      throw new Error('Player is not initialized');
    }

    var playerMatch = rawFunction.match(/^player\.(\w+)\(([\s\S]*)\);?$/);
    if (playerMatch) {
      var fn = playerMatch[1];
      var argsStr = playerMatch[2].trim();
      if (
        !Object.prototype.hasOwnProperty.call(ALLOWED_PLAYER_METHODS, fn) ||
        typeof player[fn] !== 'function'
      ) {
        throw new Error('Disallowed player method: ' + fn);
      }
      if (!argsStr) {
        return player[fn]();
      }
      var args = JSON.parse('[' + argsStr + ']');
      return player[fn].apply(player, args);
    }

    var globalMatch = rawFunction.match(/^(\w+)\(\);?$/);
    if (
      globalMatch &&
      Object.prototype.hasOwnProperty.call(ALLOWED_GLOBAL_FUNCTIONS, globalMatch[1])
    ) {
      return ALLOWED_GLOBAL_FUNCTIONS[globalMatch[1]]();
    }

    throw new Error('Disallowed function: ' + rawFunction);
  }

  window.addEventListener(
    'message',
    function (event) {
      if (event.source !== window.parent) {
        return;
      }
      if (!window.location || event.origin !== window.location.origin) {
        return;
      }
      if (typeof event.data !== 'string') {
        return;
      }

      var data;
      try {
        data = JSON.parse(event.data);
      } catch (_) {
        return;
      }

      if (!data || typeof data !== 'object' || typeof data.function !== 'string') {
        return;
      }

      var key =
        data.key !== undefined && data.key !== null ? String(data.key) : '';
      var hasKey = key.length > 0 && key !== 'null';

      try {
        var rawFunction = data.function.split('<<quote>>').join('"');
        var result = safeCall(rawFunction);
        if (hasKey) {
          var reply = {};
          reply[key] = result === undefined ? '' : result;
          event.source.postMessage(JSON.stringify(reply), event.origin);
        }
      } catch (_) {
        if (hasKey) {
          var errorReply = {};
          errorReply[key] = '';
          event.source.postMessage(JSON.stringify(errorReply), event.origin);
        }
      }
    },
    false
  );

  window.addEventListener('pagehide', stopVideoStateTimer, false);

  function initPlayer() {
    player = new window.YT.Player(playerId, {
      host: host,
      playerVars: playerVars,
      events: {
        onReady: function () {
          sendMessage('Ready', true);
        },
        onStateChange: function (event) {
          stopVideoStateTimer();
          sendMessage('StateChange', event.data);
          if (event.data === 1) {
            timerId = setInterval(function () {
              var state = {
                currentTime: player.getCurrentTime(),
                loadedFraction: player.getVideoLoadedFraction()
              };
              sendMessage('VideoState', JSON.stringify(state));
            }, videoStateUpdateInterval);
          }
        },
        onPlaybackQualityChange: function (event) {
          sendMessage('PlaybackQualityChange', event.data);
        },
        onPlaybackRateChange: function (event) {
          sendMessage('PlaybackRateChange', event.data);
        },
        onApiChange: function (event) {
          sendMessage('ApiChange', event.data);
        },
        onError: function (event) {
          stopVideoStateTimer();
          sendMessage('PlayerError', event.data);
        },
        onAutoplayBlocked: function (event) {
          sendMessage('AutoplayBlocked', event.data);
        }
      }
    });
  }

  window.onYouTubeIframeAPIReady = initPlayer;

  if (window.YT && typeof window.YT.Player === 'function') {
    initPlayer();
  } else {
    var tag = document.createElement('script');
    tag.src = 'https://www.youtube.com/iframe_api';
    tag.async = true;
    tag.onerror = function () {
      sendMessage('PlayerError', -1);
    };
    var target = document.head || document.documentElement;
    if (target) {
      target.appendChild(tag);
    }
  }
})();
