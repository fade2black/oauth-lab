def verify(token, key)
  # ruleid: jwt-decode-unsafe
  JWT.decode(token, key)
  # ruleid: jwt-decode-unsafe
  JWT.decode(token, key, true)
  # ruleid: jwt-decode-unsafe
  JWT.decode(token, nil, false)
  # ruleid: jwt-decode-unsafe
  JWT.decode(token, key, false, algorithms: [ "RS256" ])
  # ruleid: jwt-decode-unsafe
  JWT.decode(token, key, true, algorithms: [ "RS256", "none" ])
  # ruleid: jwt-decode-unsafe
  JWT.decode(token, key, true, algorithm: "none")
  # ok: jwt-decode-unsafe
  JWT.decode(token, key, true, algorithms: [ "RS256" ], iss: ISSUER, verify_iss: true)
  # ok: jwt-decode-unsafe
  JWT.decode(token, key, true, algorithm: "RS256")
  # ok: jwt-decode-unsafe
  JWT.decode(token, nil, true, algorithms: [ "RS256" ], jwks: loader)
end
