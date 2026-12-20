package mn.reflex.core.data

import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import mn.reflex.core.data.repository.AuthRepositoryImpl
import mn.reflex.core.data.repository.CartRepositoryImpl
import mn.reflex.core.data.repository.CouponRepositoryImpl
import mn.reflex.core.data.repository.FavoritesRepositoryImpl
import mn.reflex.core.data.repository.OrderRepositoryImpl
import mn.reflex.core.data.repository.ProductRepositoryImpl
import mn.reflex.core.data.repository.RecentlyViewedRepositoryImpl
import mn.reflex.core.data.repository.ReviewRepositoryImpl
import mn.reflex.core.data.repository.SearchRepositoryImpl
import mn.reflex.core.data.repository.StockAlertRepositoryImpl
import mn.reflex.core.data.repository.UserRepositoryImpl
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.CouponRepository
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.OrderRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.repository.RecentlyViewedRepository
import mn.reflex.core.domain.repository.ReviewRepository
import mn.reflex.core.domain.repository.SearchRepository
import mn.reflex.core.domain.repository.StockAlertRepository
import mn.reflex.core.domain.repository.UserRepository
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
abstract class DataModule {

    @Binds @Singleton
    abstract fun bindProductRepository(impl: ProductRepositoryImpl): ProductRepository

    @Binds @Singleton
    abstract fun bindAuthRepository(impl: AuthRepositoryImpl): AuthRepository

    @Binds @Singleton
    abstract fun bindOrderRepository(impl: OrderRepositoryImpl): OrderRepository

    @Binds @Singleton
    abstract fun bindUserRepository(impl: UserRepositoryImpl): UserRepository

    @Binds @Singleton
    abstract fun bindCartRepository(impl: CartRepositoryImpl): CartRepository

    @Binds @Singleton
    abstract fun bindFavoritesRepository(impl: FavoritesRepositoryImpl): FavoritesRepository

    @Binds @Singleton
    abstract fun bindSearchRepository(impl: SearchRepositoryImpl): SearchRepository

    @Binds @Singleton
    abstract fun bindReviewRepository(impl: ReviewRepositoryImpl): ReviewRepository

    @Binds @Singleton
    abstract fun bindRecentlyViewedRepository(impl: RecentlyViewedRepositoryImpl): RecentlyViewedRepository

    @Binds @Singleton
    abstract fun bindCouponRepository(impl: CouponRepositoryImpl): CouponRepository

    @Binds @Singleton
    abstract fun bindStockAlertRepository(impl: StockAlertRepositoryImpl): StockAlertRepository
}
