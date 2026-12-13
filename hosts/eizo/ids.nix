# Fixed IDs, the same on the host and in containers. They match the owners of
# the files on the NAS volumes.
{
  uids = {
    xbmc = 998;
    transmission = 114;
    flexget = 999;
    mysql = 129;
  };
  gids = {
    nas = 999;
    xbmc = 997;
    flexget = 998;
    mysql = 134;
  };
}
