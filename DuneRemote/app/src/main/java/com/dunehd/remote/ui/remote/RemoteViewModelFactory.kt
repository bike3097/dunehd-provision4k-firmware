package com.dunehd.remote.ui.remote

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import com.dunehd.remote.domain.repository.DeviceDiscovery
import com.dunehd.remote.domain.repository.DeviceWaker
import com.dunehd.remote.domain.repository.EmbyRepository
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore

class RemoteViewModelFactory(
    private val repository: RemoteRepository,
    private val settingsStore: SettingsStore,
    private val discovery: DeviceDiscovery,
    private val waker: DeviceWaker,
    private val embyRepository: EmbyRepository
) : ViewModelProvider.Factory {
    @Suppress("UNCHECKED_CAST")
    override fun <T : ViewModel> create(modelClass: Class<T>): T {
        if (modelClass.isAssignableFrom(RemoteViewModel::class.java)) {
            return RemoteViewModel(repository, settingsStore, discovery, waker, embyRepository) as T
        }
        throw IllegalArgumentException("Unknown ViewModel class: ${modelClass.name}")
    }
}
