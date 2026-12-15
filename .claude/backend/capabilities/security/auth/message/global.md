# Les messages

`message/` porte `AuthMessages` (`AuthRuntime.messages`), par qui part tout ce que `auth`
envoie à une personne : les courriels des codes et des liens, les SMS des codes, et les
avis au titulaire d'un compte. Le gabarit du rôle, le lien vers la page de l'application,
la ligne qui lie un code SMS à son site, l'adresse IP et le `User-Agent` d'un avis s'y
décident en un seul endroit, et `canSend` et `canSendSms` disent aux flux qui peuvent s'en
passer si le courriel ou les SMS sont ouverts. Les courriels et les avis sont dans `mail/`
(`backend/capabilities/security/auth/message/mail.md`), les SMS dans `sms/` (`backend/capabilities/security/auth/message/sms.md`).
