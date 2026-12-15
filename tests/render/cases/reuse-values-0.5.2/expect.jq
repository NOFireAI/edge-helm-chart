.configMapCapture == {"clearText": false, "captureCap": 4096, "redactKeyPatterns": []}
and .envCapture == {"clearText": false, "captureCap": 4096, "redactKeyPatterns": []}
and (.publisher | has("commandPoll") | not)
