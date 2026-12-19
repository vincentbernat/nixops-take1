# Fixed IDs, the same on the host and in containers. They match the owners of
# the files on the NAS volumes.
{
  uids = {
    flexget = 999;
  };
  gids = {
    nas = 999;
  };
}
