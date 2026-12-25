// The owner of Otakase: whoever signs in with the Discord or the Google login
// in the secrets ADMIN_DISCORD_ID and ADMIN_GOOGLE_ID. The right hangs on the
// login, so a deleted and newly made account has it again.

/** Whether this login is one of the owner's. */
export const isOwnerLogin = (env, provider, id) =>
  Boolean(id) && id === { discord: env.ADMIN_DISCORD_ID, google: env.ADMIN_GOOGLE_ID }[provider];

/** Whether the account holds one of the owner's logins. */
export async function isOwner(env, account) {
  const { results } = await env.DB.prepare(
    'SELECT i.provider, i.provider_user_id AS id FROM identities i JOIN accounts a ON a.id = i.account_id WHERE i.account_id = ? AND a.banned = 0',
  ).bind(account).all();
  return results.some((login) => isOwnerLogin(env, login.provider, login.id));
}
