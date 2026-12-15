# Les SMS

`message/sms/` porte `AuthSms`, ce que reçoivent les mots d'un SMS. Le SMS part par la
capacité `sms` (`backend/capabilities/messages/sms.md`), et les barrières qui protègent contre la fraude
au SMS sont dans `backend/capabilities/security/auth/sign_in.md`, « La connexion par SMS ».

Les mots sont ceux du rôle (`..smsText((sms) => ...)`, une fonction d'`AuthSms`, qui porte
le but, le rôle, le numéro, le code et sa durée) ou ceux de scribe (« Your code is 123456.
It expires in 10 minutes. »). Quels que soient les mots, `auth` ajoute la ligne
`@<hôte de PUBLIC_URL> #<code>` à la fin : un téléphone qui la lit ne propose le code qu'à
ce site, si bien qu'une page qui imite le site ne se le fait pas remplir. Sans `SMS_URL`, l'appel
lève une `StateError`.
