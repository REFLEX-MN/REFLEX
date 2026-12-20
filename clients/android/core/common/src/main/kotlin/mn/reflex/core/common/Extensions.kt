package mn.reflex.core.common

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart

fun <T> Flow<T>.asResult(): Flow<Result<T>> =
    map<T, Result<T>> { Result.Success(it) }
        .onStart { emit(Result.Loading) }
        .catch { emit(Result.Error(it)) }

fun <T> Result<T>.getOrDefault(default: T): T = when (this) {
    is Result.Success -> data
    else -> default
}

fun String.normalizePhone(): String {
    val digits = filter { it.isDigit() }
    return when {
        digits.startsWith("976") && digits.length == 11 -> digits.takeLast(8)
        digits.length == 8 -> digits
        else -> digits
    }
}
