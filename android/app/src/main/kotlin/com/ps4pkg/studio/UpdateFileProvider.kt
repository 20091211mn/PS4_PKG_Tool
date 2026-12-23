package com.ps4pkg.studio

import androidx.core.content.FileProvider

/** Own subclass so it never clashes with a FileProvider declared by a plugin. */
class UpdateFileProvider : FileProvider()
