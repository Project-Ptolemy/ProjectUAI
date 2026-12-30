package dev.projectuai.relay.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import dev.projectuai.relay.data.Appearance

/** Colors Material has no name for. Both ramps match Cowork's style.css. */
@Immutable
internal class RelayColors(
    val sunk: Color, val line: Color, val brand: Color, val brandSoft: Color, val brandLine: Color,
    val quiet: Color, val good: Color, val dark: Boolean,
)

private val DARK = RelayColors(sunk = Color(0xFF1E1E1C), line = Color(0xFF2C2C29), brand = Color(0xFFDC7E5B),
    brandSoft = Color(0xFF33251F), brandLine = Color(0xFF5A3B2E), quiet = Color(0xFFA3A198), good = Color(0xFF8CC79F), dark = true)
private val LIGHT = RelayColors(sunk = Color(0xFFF3F1EA), line = Color(0xFFEAE7DD), brand = Color(0xFFC9623F),
    brandSoft = Color(0xFFF8EBE4), brandLine = Color(0xFFEDCFC1), quiet = Color(0xFF67645C), good = Color(0xFF3A7350), dark = false)

internal val LocalRelayColors = staticCompositionLocalOf { DARK }

private val darkScheme = darkColorScheme(
    primary = Color(0xFFD97757), onPrimary = Color(0xFF1D120D),
    primaryContainer = Color(0xFF33251F), onPrimaryContainer = Color(0xFFEDA182),
    secondary = Color(0xFFEDA182), onSecondary = Color(0xFF1D120D),
    secondaryContainer = Color(0xFF33251F), onSecondaryContainer = Color(0xFFEDA182),
    tertiary = Color(0xFF8CC79F), onTertiary = Color(0xFF12241A),
    background = Color(0xFF171716), onBackground = Color(0xFFF5F4EE),
    surface = Color(0xFF232321), onSurface = Color(0xFFF5F4EE),
    surfaceVariant = Color(0xFF2E2E2B), onSurfaceVariant = Color(0xFFC2BFB5),
    surfaceContainerLow = Color(0xFF232321), surfaceContainer = Color(0xFF232321),
    surfaceContainerHigh = Color(0xFF2A2A27), surfaceContainerHighest = Color(0xFF373733),
    outline = Color(0xFF76746D), outlineVariant = Color(0xFF3A3A36),
    error = Color(0xFFF2988F), onError = Color(0xFF38130F), errorContainer = Color(0xFF38231F), onErrorContainer = Color(0xFFF2988F),
)

private val lightScheme = lightColorScheme(
    primary = Color(0xFFB4532F), onPrimary = Color(0xFFFFFFFF),
    primaryContainer = Color(0xFFF8EBE4), onPrimaryContainer = Color(0xFFA04523),
    secondary = Color(0xFFA04523), onSecondary = Color(0xFFFFFFFF),
    secondaryContainer = Color(0xFFF8EBE4), onSecondaryContainer = Color(0xFFA04523),
    tertiary = Color(0xFF3A7350), onTertiary = Color(0xFFFFFFFF),
    background = Color(0xFFFAF9F5), onBackground = Color(0xFF1F1E1B),
    surface = Color(0xFFFFFFFF), onSurface = Color(0xFF1F1E1B),
    surfaceVariant = Color(0xFFF0EEE6), onSurfaceVariant = Color(0xFF55524A),
    surfaceContainerLow = Color(0xFFFFFFFF), surfaceContainer = Color(0xFFFFFFFF),
    surfaceContainerHigh = Color(0xFFFFFFFF), surfaceContainerHighest = Color(0xFFE7E3D8),
    outline = Color(0xFF8A867B), outlineVariant = Color(0xFFE1DDD1),
    error = Color(0xFFB33743), onError = Color(0xFFFFFFFF), errorContainer = Color(0xFFFBEEEE), onErrorContainer = Color(0xFFB33743),
)

// Material's defaults space small text widely; the other Project UAI apps do not.
private val type = Typography().run {
    copy(titleMedium = titleMedium.copy(letterSpacing = 0.sp), titleSmall = titleSmall.copy(letterSpacing = 0.sp, fontWeight = FontWeight.SemiBold),
        bodyLarge = bodyLarge.copy(letterSpacing = 0.sp, lineHeight = 22.sp), bodyMedium = bodyMedium.copy(letterSpacing = 0.sp),
        bodySmall = bodySmall.copy(letterSpacing = 0.sp, fontSize = 12.5.sp), labelLarge = labelLarge.copy(letterSpacing = 0.sp),
        labelMedium = labelMedium.copy(letterSpacing = 0.sp))
}

@Composable
internal fun appearanceIsDark(appearance: Appearance): Boolean = when (appearance) {
    Appearance.SYSTEM -> isSystemInDarkTheme()
    Appearance.LIGHT -> false
    Appearance.DARK -> true
}

@Composable
fun RelayTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalRelayColors provides if (dark) DARK else LIGHT) {
        MaterialTheme(colorScheme = if (dark) darkScheme else lightScheme, typography = type) {
            Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background, content = content)
        }
    }
}
