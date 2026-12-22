{
{{ if ne .Type "user" }}{{ fail "automation signs user certificates only" }}{{ end }}
  "type": {{ toJson .Type }},
  "keyId": {{ toJson .KeyID }},
  "principals": ["automation"],
  "extensions": {{ toJson .Extensions }},
  "criticalOptions": {{ toJson .CriticalOptions }}
}
