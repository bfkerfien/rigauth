<?php
return [
 'eve'=>[
  'client_id'=>env('EVE_SSO_CLIENT_ID'),
  'client_secret'=>env('EVE_SSO_CLIENT_SECRET'),
  'redirect_uri'=>env('EVE_SSO_REDIRECT_URI'),
  'scopes'=>array_values(array_filter(preg_split('/\s+/',trim((string)env('EVE_SSO_SCOPES',''))))),
  'admin_character_ids'=>array_values(array_filter(array_map('intval',explode(',',(string)env('RIGAUTH_ADMIN_CHARACTER_IDS',''))))),
 ],
];
