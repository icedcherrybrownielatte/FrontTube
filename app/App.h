// Leaving the app. It runs under two home screens:
// - the Apple TV's own home screen (opened from its tile, tile/Tile.m): the remote's buttons come straight to the app,
//   and the home screen comes back when the app's process ends;
// - ATVHome: the buttons come over its socket (Remote.h), and ATVHome closes the app when asked with a Darwin
//   notification.
// The way the buttons arrive tells which one it is.
void AppClose(void);
