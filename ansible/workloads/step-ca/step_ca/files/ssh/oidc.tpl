{
{{ if ne .Type "user" }}{{ fail "oidc signs user certificates only" }}{{ end }}
{{ if not .Token.preferred_username }}{{ fail "oidc token missing preferred_username claim" }}{{ end }}
  "type": {{ toJson .Type }},
  "keyId": {{ toJson .Token.preferred_username }},
  "principals": {{ toJson (list .Token.preferred_username) }},
  "extensions": {{ toJson .Extensions }},
  "criticalOptions": {{ toJson .CriticalOptions }}
}
