// control.flisk.si: static files in public/, served without running this code. Only /download/* comes here, so the
// link always follows the latest GitHub release.
const ZIP = 'https://github.com/flisk-sh/control/releases/latest/download/Flisk-Control-macOS.zip';

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname === '/download/mac') return Response.redirect(ZIP, 302);
    return env.ASSETS.fetch(request);
  },
};
