package localauth

import "os"

// privateFile reports whether info is a regular file. Windows has no Unix
// mode bits; the user profile ACL guards the directory.
func privateFile(info os.FileInfo) bool { return info.Mode().IsRegular() }
