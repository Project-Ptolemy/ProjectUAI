package dev.projectuai.relay.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

internal val PanelShape = RoundedCornerShape(18.dp)
private val ControlShape = RoundedCornerShape(14.dp)

@Composable
internal fun PageTitle(text: String) {
    Text(text, Modifier.padding(start = 4.dp, top = 12.dp, bottom = 4.dp).semantics { heading() }, fontSize = 30.sp, lineHeight = 36.sp,
        fontWeight = FontWeight.SemiBold, letterSpacing = (-0.6).sp)
}

/** A titled group of rows separated by hairlines. */
@Composable
internal fun Section(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, Modifier.padding(horizontal = 4.dp).semantics { heading() }, style = MaterialTheme.typography.titleSmall,
            color = LocalRelayColors.current.quiet)
        Panel(content = content)
    }
}

@Composable
internal fun Panel(modifier: Modifier = Modifier, color: Color = MaterialTheme.colorScheme.surface,
    line: Color = MaterialTheme.colorScheme.outlineVariant, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().clip(PanelShape).background(color).border(1.dp, line, PanelShape), content = content)
}

@Composable
internal fun RowLine() = HorizontalDivider(Modifier.padding(horizontal = 16.dp), color = LocalRelayColors.current.line)

/** One setting. The whole row is the target whenever it does something. */
@Composable
internal fun SettingRow(title: String, detail: String? = null, onClick: (() -> Unit)? = null, enabled: Boolean = true,
    trailing: (@Composable () -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(enabled = enabled, role = Role.Button, onClick = onClick) else Modifier)
            .heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurface.copy(alpha = if (enabled) 1f else 0.5f))
            if (detail != null) Text(detail, style = MaterialTheme.typography.bodySmall, color = LocalRelayColors.current.quiet, lineHeight = 17.sp)
        }
        trailing?.invoke()
    }
}

@Composable
internal fun ToggleRow(title: String, detail: String, checked: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onChange)
            .heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = LocalRelayColors.current.quiet, lineHeight = 17.sp)
        }
        Switch(checked = checked, enabled = enabled, onCheckedChange = null)
    }
}

/** Text at the end of a row: a result, or what tapping the row does. */
@Composable
internal fun RowValue(text: String, action: Boolean = false, good: Boolean = false) {
    Text(text, style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.End, color = when {
        action -> MaterialTheme.colorScheme.primary
        good -> LocalRelayColors.current.good
        else -> LocalRelayColors.current.quiet
    })
}

@Composable
internal fun Segments(options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().padding(12.dp).clip(ControlShape).background(MaterialTheme.colorScheme.surfaceVariant).padding(4.dp).selectableGroup()) {
        options.forEachIndexed { index, label ->
            val chosen = index == selected
            Box(Modifier.weight(1f).clip(RoundedCornerShape(11.dp))
                .background(if (chosen) MaterialTheme.colorScheme.background else Color.Transparent)
                .selectable(selected = chosen, role = Role.RadioButton, onClick = { onSelect(index) }).heightIn(min = 44.dp).padding(horizontal = 6.dp),
                contentAlignment = Alignment.Center) {
                Text(label, style = MaterialTheme.typography.labelLarge,
                    color = if (chosen) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
internal fun MainButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true, strong: Boolean = true, onClick: () -> Unit) {
    Button(onClick = onClick, enabled = enabled, modifier = modifier.heightIn(min = 54.dp), shape = ControlShape,
        colors = if (strong) ButtonDefaults.buttonColors() else ButtonDefaults.buttonColors(
            containerColor = MaterialTheme.colorScheme.surface, contentColor = MaterialTheme.colorScheme.onSurface),
        border = if (strong) null else BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
        Text(text, style = MaterialTheme.typography.titleSmall, textAlign = TextAlign.Center)
    }
}

/** Something that needs the person, with the one thing that settles it. */
@Composable
internal fun Notice(title: String, detail: String, action: String, onAction: () -> Unit, onDismiss: (() -> Unit)? = null) {
    val colors = LocalRelayColors.current
    Panel(color = colors.brandSoft, line = colors.brandLine) {
        Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, lineHeight = 18.sp)
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                TextAction(action, onAction)
                if (onDismiss != null) TextAction("Not now", onDismiss, quiet = true)
            }
        }
    }
}

@Composable
internal fun TextAction(text: String, onClick: () -> Unit, quiet: Boolean = false, enabled: Boolean = true) {
    Box(Modifier.clip(RoundedCornerShape(8.dp)).clickable(enabled = enabled, role = Role.Button, onClick = onClick).heightIn(min = 48.dp),
        contentAlignment = Alignment.CenterStart) {
        Text(text, style = MaterialTheme.typography.labelLarge, color = when {
            !enabled -> LocalRelayColors.current.quiet.copy(alpha = 0.5f)
            quiet -> LocalRelayColors.current.quiet
            else -> MaterialTheme.colorScheme.primary
        })
    }
}

@Composable
internal fun Dot(color: Color, modifier: Modifier = Modifier) = Box(modifier.size(8.dp).background(color, CircleShape))
