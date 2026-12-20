package mn.reflex.session

import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import javax.inject.Singleton
import mn.reflex.core.domain.repository.CustomerSessionCleaner

@Module
@InstallIn(SingletonComponent::class)
abstract class AppSessionModule {
    @Binds
    @Singleton
    abstract fun bindCustomerSessionCleaner(
        impl: AppCustomerSessionCleaner
    ): CustomerSessionCleaner
}
